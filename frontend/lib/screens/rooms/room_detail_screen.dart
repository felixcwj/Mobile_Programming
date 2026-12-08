import 'package:flutter/material.dart';
import '../../l10n/planit_l10n.dart';
import 'package:flutter/services.dart';

import '../../models/plan_room.dart';
import '../../services/rooms_controller.dart';
import '../../widgets/scroll_time_picker.dart';
import 'ai_result_screen.dart';
import 'room_widgets.dart';
import 'room_preference_editor.dart';
import 'room_conditions_screen.dart';
import '../../services/planit_api.dart';
import '../../widgets/planit_loading.dart';
import '../profile/profile_widgets.dart';
import '../../widgets/planit_notice.dart';

class RoomDetailScreen extends StatelessWidget {
  const RoomDetailScreen({
    super.key,
    required this.roomId,
    required this.controller,
    this.onConfirmed,
  });
  final String roomId;
  final RoomsController controller;
  final ValueChanged<PlanRoom>? onConfirmed;

  Future<void> _copyCode(BuildContext context, String code) async {
    try {
      await Clipboard.setData(ClipboardData(text: code));
      if (!context.mounted) return;
      showPlanitNotice(context, Text(l10n(context).inviteCodeCopied));
    } catch (_) {
      if (!context.mounted) return;
      showPlanitNotice(context, Text(l10n(context).pressAndHoldTheCodeToCopy));
    }
  }

  Future<void> _pickSchedule(BuildContext context, PlanRoom room) async {
    try {
      await controller.verifyScheduleOwner(room.id);
    } on PlanitApiException catch (error) {
      if (context.mounted) showPlanitNotice(context, Text(displayError(context, error)));
      return;
    }
    if (!context.mounted) return;
    final date = await showDatePicker(
      context: context,
      initialDate: room.date ?? DateTime.now(),
      firstDate: DateTime(1900),
      lastDate: DateTime(2200, 12, 31),
      helpText: l10n(context).planDate,
      confirmText: l10n(context).select,
      cancelText: l10n(context).cancel,
      builder: (context, child) =>
          Theme(data: profileTheme(context), child: child!),
    );
    if (date == null || !context.mounted) return;
    final dayChanged = room.date == null || !DateUtils.isSameDay(date, room.date);
    if (controller.online && room.status == RoomStatus.confirmed) {
      if (!dayChanged) return;
      try {
        await controller.changeConfirmedDateRemote(
          room.id,
          date,
          expectedVersion: room.appointmentVersion,
        );
        if (!context.mounted) return;
        showPlanitNotice(
          context,
          Text(l10n(context).confirmedPlanDateChanged),
        );
      } on PlanitApiException catch (e) {
        if (context.mounted)
          showPlanitNotice(context, Text(displayError(context, e)));
      }
      return;
    }
    final time = await showScrollTimePicker(
      context,
      initialMinutes: room.date == null
          ? 13 * 60
          : room.date!.hour * 60 + room.date!.minute,
      title: l10n(context).planTime,
    );
    if (time == null || !context.mounted) return;
    try {
      final selected = scrollTimeOnDate(date, time);
      if (controller.online) {
        await controller.setDateRemote(room.id, selected, expectedVersion: room.appointmentVersion);
      } else {
        controller.setDate(room.id, selected);
      }
      if (context.mounted)
        showPlanitNotice(context, Text(
          room.date != null && dayChanged && controller.online
              ? l10n(context).confirmedPlanDateChanged
              : l10n(context).planDateSaved,
        ));
    } on PlanitApiException catch (e) {
      if (context.mounted)
        showPlanitNotice(context, Text(displayError(context, e)));
    }
  }

  Future<void> _removeSchedule(BuildContext context, PlanRoom room) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n(context).removeTheScheduledDate),
        content: Text(l10n(context).theRoomStaysOpenTheEventWill),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n(context).cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n(context).removeDate),
          ),
        ],
      ),
    );
    if (accepted == true) {
      try {
        if (controller.online) {
          await controller.setDateRemote(roomId, null, expectedVersion: room.appointmentVersion);
        } else {
          controller.setDate(roomId, null);
        }
      } on PlanitApiException catch (e) {
        if (context.mounted)
          showPlanitNotice(context, Text(displayError(context, e)));
      }
    }
  }

  Future<void> _leaveRoom(BuildContext context) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n(context).leaveThisRoom),
        content: Text(l10n(context).otherMembersWillKeepThePlanAnd),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(l10n(context).cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(l10n(context).leave),
          ),
        ],
      ),
    );
    if (accepted != true || !context.mounted) return;
    try {
      if (controller.online) {
        await controller.leaveRemote(roomId);
      } else {
        throw const PlanitApiException('서버 연결 후 방에서 나갈 수 있습니다.');
      }
      if (!context.mounted) return;
      Navigator.of(context).pop();
      showPlanitNotice(context, Text(l10n(context).youLeftTheRoom));
    } on PlanitApiException catch (e) {
      if (context.mounted)
        showPlanitNotice(context, Text(displayError(context, e)));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      if (!controller.rooms.any((r) => r.id == roomId)) {
        return const SizedBox.shrink();
      }
      final room = controller.room(roomId);
      final ended = room.status == RoomStatus.confirmed &&
          (room.end?.isAfter(DateTime.now()) == false);
      final korean = Localizations.localeOf(context).languageCode == 'ko';
      final issue = controller.recommendationIssue(roomId);
      final awaitingNames = room.members.where((member) => !member.submitted).map((member) => displayMemberName(context, member)).join(', ');
      final ownMembers = room.members.where((member) => member.isSelf);
      final me = ownMembers.isEmpty ? null : ownMembers.first;
      return RoomPageScaffold(
        title: l10n(context).ourPlan,
        child: PlanitLoadingOverlay(
          loading: controller.isSubmittingRecommendation(roomId),
          message: l10n(context).generatingAiRecommendations,
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: RoomStatusBadge(
                  status: room.status,
                  allSubmitted: room.allSubmitted,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                room.title,
                style: const TextStyle(
                  fontSize: 24,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                  color: roomInk,
                ),
              ),
              if (room.subtitle.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  korean ? room.subtitle : room.subtitleEn,
                  style: const TextStyle(color: roomMuted, fontSize: 14),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: (korean ? room.keywords : room.keywordsEn)
                      .map((tag) => Chip(label: Text('#$tag'), visualDensity: VisualDensity.compact))
                      .toList(),
                ),
              ],
              const SizedBox(height: 10),
              Text(
                roomDate(room.date, context: context),
                style: const TextStyle(
                  color: roomMuted,
                  fontSize: 13,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 4),
              if (controller.canConfirm(roomId) && !ended) Wrap(
                spacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: () => _pickSchedule(context, room),
                    icon: const Icon(Icons.calendar_month_outlined, size: 16),
                    label: Text(
                      room.date == null
                          ? l10n(context).setPlanDate
                          : l10n(context).changePlanDate,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  if (room.date != null && room.status != RoomStatus.confirmed)
                    TextButton(
                      onPressed: () => _removeSchedule(context, room),
                      child: Text(
                        l10n(context).removeDate,
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              RoomPanel(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 4,
                ),
                child: Row(
                  children: [
                    Text(
                      l10n(context).inviteCode,
                      style: TextStyle(color: roomMuted, fontSize: 11),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: SelectableText(
                        room.inviteCode,
                        style: const TextStyle(
                          color: roomBlue,
                          fontSize: 13,
                          letterSpacing: 1,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: l10n(context).copyInviteCode,
                      onPressed: () => _copyCode(context, room.inviteCode),
                      icon: const Icon(
                        Icons.copy_outlined,
                        size: 17,
                        color: roomBlue,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              if (controller.hasRoomLoadError(roomId))
                TextButton(
                  onPressed: () async {
                    try {
                      await controller.refresh();
                    } on PlanitApiException catch (error) {
                      if (context.mounted) {
                        showPlanitNotice(context, Text(displayError(context, error)));
                      }
                    }
                  },
                  child: Text(korean ? '방 정보를 다시 불러오기' : 'Reload room'),
                ),
              if (controller.online && room.status == RoomStatus.confirmed && room.course.isEmpty)
                Text(korean ? '확정 당시 코스 기록을 불러올 수 없습니다.' : 'The original confirmed itinerary is unavailable.'),
              if (controller.isRecommending(roomId))
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(l10n(context).generatingAiRecommendations),
                ),
              if (controller.online && !controller.isRecommending(roomId) && room.status != RoomStatus.confirmed && room.course.isEmpty)
                Text(room.date == null
                        ? (korean ? '방장이 약속 날짜를 설정하면 조건을 입력할 수 있어요.' : 'Waiting for the host to set the date.')
                        : !room.allSubmitted
                            ? '${l10n(context).waitingForRoomPreferences} $awaitingNames'
                            : controller.canGenerate(roomId)
                                ? (korean ? '아래 버튼에서 코스를 생성할 수 있어요.' : 'Generate an itinerary using the button below.')
                                : (korean ? '방장이 코스를 생성하면 여기서 함께 볼 수 있어요.' : 'The itinerary will appear here when the host creates it.')),
              if (issue != null && !controller.isRecommending(roomId) && room.status != RoomStatus.confirmed)
                Text('${displayError(context, issue)} ${l10n(context).recommendationRetryHint}'),
              if (me != null) ...[
                if (controller.online)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: FilledButton.icon(
                      onPressed: room.status == RoomStatus.confirmed || room.date == null
                          ? null
                          : () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => RoomConditionsScreen(
                                  controller: controller,
                                  roomId: roomId,
                                  initialDate: room.date,
                                  initialRegion: room.region,
                                ),
                              ),
                            ),
                      icon: const Icon(Icons.tune),
                      label: Text(
                        me.submitted
                            ? l10n(context).editMyPlanPreferences
                            : l10n(context).enterMyPlanPreferences,
                      ),
                    ),
                  )
                else
                  RoomPreferenceEditor(
                    key: ValueKey('room-preferences-$roomId'),
                    initialText: me.summary,
                    readOnly: room.status == RoomStatus.confirmed,
                    onSave: (text) => controller.saveMyPreference(roomId, text),
                  ),
                const SizedBox(height: 24),
              ],
              if (controller.online && controller.canGenerate(roomId) &&
                  room.allSubmitted && room.date != null &&
                  room.status != RoomStatus.confirmed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: OutlinedButton.icon(
                    key: const ValueKey('generate-room-recommendations'),
                    icon: const Icon(Icons.auto_awesome),
                    label: Text(
                      controller.isRecommending(roomId)
                          ? l10n(context).generatingAiRecommendations
                          : room.course.isEmpty
                              ? l10n(context).generateFirstItinerary
                              : l10n(context).regenerateAiRecommendations,
                    ),
                    onPressed: controller.isRecommending(roomId)
                        ? null
                        : () async {
                            try {
                              await controller.recommendRemote(roomId);
                            } on PlanitApiException catch (e) {
                              if (context.mounted)
                                showPlanitNotice(
                                  context,
                                  Text(displayError(context, e)),
                                );
                            }
                          },
                  ),
                ),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 6,
                children: [
                  Text(
                    l10n(context).members,
                    style: TextStyle(
                      color: roomInk,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    l10n(
                      context,
                    ).submittedCount(room.submittedCount, room.members.length),
                    style: const TextStyle(color: roomMuted, fontSize: 12),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              RoomPanel(
                child: Column(
                  children: [
                    for (var i = 0; i < room.members.length; i++) ...[
                      if (i > 0)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          child: Divider(height: 1, color: Color(0xFFE6EFF5)),
                        ),
                      _member(context, room.members[i]),
                    ],
                  ],
                ),
              ),
              if (controller.online && controller.canConfirm(roomId) &&
                  room.status == RoomStatus.confirmed)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.edit_calendar_outlined),
                    label: Text(ended
                        ? (korean ? '이 방에서 새 약속 계획하기' : 'Plan a new meeting in this room')
                        : (korean ? '확정 취소하고 코스 수정하기' : 'Reopen itinerary for editing')),
                    onPressed: () async {
                      final accepted = await showDialog<bool>(
                        context: context,
                        builder: (dialogContext) => AlertDialog(
                          title: Text(korean ? '코스를 다시 수정할까요?' : 'Reopen this itinerary?'),
                          content: Text(ended
                              ? (korean ? '지난 약속 기록은 남고, 새 날짜를 정한 뒤 조건과 코스를 다시 만들 수 있어요.' : 'Past history is kept. Set a new date to plan another itinerary.')
                              : (korean ? '변경한 날짜는 그대로 유지하고, 참여자들이 조건을 다시 수정할 수 있어요.' : 'The current date is kept and members can edit their preferences again.')),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(dialogContext, false),
                              child: Text(l10n(context).cancel),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(dialogContext, true),
                              child: Text(korean ? '수정하기' : 'Reopen'),
                            ),
                          ],
                        ),
                      );
                      if (accepted != true || !context.mounted) return;
                      try {
                        await controller.reopenRemote(roomId, expectedVersion: room.appointmentVersion);
                      } on PlanitApiException catch (error) {
                        if (context.mounted) {
                          showPlanitNotice(context, Text(displayError(context, error)));
                        }
                      }
                    },
                  ),
                ),
              if (room.course.isNotEmpty) ...[
                const SizedBox(height: 24),
                RoomAction(
                  label: room.status == RoomStatus.confirmed
                      ? l10n(context).viewConfirmedItinerary
                      : room.recommendationStale
                          ? l10n(context).viewPreviousItinerary
                          : l10n(context).viewSuggestedItinerary,
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => AiResultScreen(
                        roomId: roomId,
                        controller: controller,
                        onConfirmed: onConfirmed,
                      ),
                    ),
                  ),
                ),
              ],
              if (controller.online) ...[
                const SizedBox(height: 22),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () => _leaveRoom(context),
                    icon: const Icon(Icons.exit_to_app, size: 18),
                    label: Text(l10n(context).leaveRoom),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );

  Widget _member(BuildContext context, RoomMember member) => Row(
    key: ValueKey('room-member-${member.name}'),
    children: [
      ProfileAvatar(bytes: member.photoBytes, radius: 18),
      const SizedBox(width: 10),
      if (member.isOwner) ...[
        Text('👑', semanticsLabel: Localizations.localeOf(context).languageCode == 'ko' ? '방장' : 'Host'),
        const SizedBox(width: 6),
      ],
      Expanded(
        child: Text(
          controller.online
              ? '${displayMemberName(context, member)} (${member.isOwner
                  ? (Localizations.localeOf(context).languageCode == 'ko' ? '방장' : 'Host')
                  : (Localizations.localeOf(context).languageCode == 'ko' ? '팀원' : 'Member')})'
              : switch ((member.isSelf, member.displayNumber)) {
                  (true, _) when member.name == '나' => l10n(context).me,
                  (false, final number?) => l10n(context).numberedMember(number),
                  _ => member.name,
                },
          style: const TextStyle(
            color: roomInk,
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      const SizedBox(width: 8),
      Icon(
        member.submitted
            ? Icons.check_circle_outline_rounded
            : Icons.circle_outlined,
        color: member.submitted ? roomBlue : roomMuted,
        size: 15,
      ),
      const SizedBox(width: 5),
      Text(
        member.submitted ? l10n(context).submitted : l10n(context).pending,
        style: TextStyle(
          color: member.submitted ? roomBlue : roomMuted,
          fontSize: 11,
        ),
      ),
    ],
  );
}
