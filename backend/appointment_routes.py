from datetime import date, datetime, time, timezone
from typing import Annotated
from zoneinfo import ZoneInfo

from fastapi import APIRouter, Depends, HTTPException
from firebase_admin import firestore
from pydantic import BaseModel, Field, model_validator


KST = ZoneInfo("Asia/Seoul")


class AppointmentDateChange(BaseModel):
    date: date
    version: int = Field(ge=1)
    additional_notes: str | None = Field(default=None, max_length=1000, description='일정 변경에 반영할 자유 서술 기타 사항')

    @model_validator(mode='after')
    def clean_notes(self):
        if self.additional_notes is not None:
            self.additional_notes = self.additional_notes.strip()
        return self


class RoomScheduleInput(BaseModel):
    starts_at: datetime | None = None
    version: int = Field(default=0, ge=0)

    @model_validator(mode="after")
    def validate_schedule(self):
        if self.starts_at is not None and self.starts_at.tzinfo is None:
            raise ValueError("약속 시작 시각에는 시간대 정보가 필요합니다.")
        return self


class AppointmentConfirmation(BaseModel):
    recommendation_revision: str = Field(min_length=1)
    version: int | None = Field(default=None, ge=1)


class AppointmentReopen(BaseModel):
    version: int = Field(ge=1)


def appointment_window(day, start, end):
    starts = datetime.combine(day, time.fromisoformat(start), KST)
    ends = datetime.combine(day, time.fromisoformat(end), KST)
    if ends <= starts:
        raise HTTPException(409, "약속의 종료 시각은 시작 시각보다 늦어야 합니다.")
    return starts.astimezone(timezone.utc), ends.astimezone(timezone.utc)


def _confirmed_course(appointment, recommendation):
    if appointment.get("course"):
        return appointment["course"]
    plan = recommendation.get("plan") or {}
    revision = appointment.get("recommendation_revision")
    if revision and revision == (recommendation.get("recommendation_id") or recommendation.get("source_revision")) and (
        str(plan.get("date")) == appointment.get("date")
    ):
        return plan.get("stops") or []
    return []


def appointment_visible_in_calendar(appointment, history_ref):
    if not appointment or appointment["ends_at"] > datetime.now(timezone.utc):
        return True
    record = history_ref.get().to_dict() or {}
    return (record.get("status") == "active"
            and record.get("appointment_version") == appointment["version"])


def appointment_history_data(room_id, room, appointment, uid, status="active"):
    return {
        "room_id": room_id,
        "title": room.get("title") or "새 약속방",
        "date": appointment["date"],
        "starts_at": appointment["starts_at"],
        "ends_at": appointment["ends_at"],
        "location": appointment.get("location", ""),
        "additional_notes": appointment.get("additional_notes", ""),
        "appointment_version": appointment["version"],
        "status": status,
        "uid": uid,
        "updated_at": firestore.SERVER_TIMESTAMP,
    }

def make_appointment_router(db, current_user, collect_constraints):
    router = APIRouter(tags=["appointments"])
    User = Annotated[dict, Depends(current_user)]

    def room_ref(room_id):
        return db.collection("rooms").document(room_id)

    def own_history(uid, room_id):
        return db.collection("users").document(uid).collection("appointment_history").document(room_id)

    def room_for_member(room_id, uid):
        snap = room_ref(room_id).get()
        if not snap.exists:
            raise HTTPException(404, "약속 방을 찾을 수 없습니다.")
        data = snap.to_dict() or {}
        if uid not in data.get("member_uids", []):
            raise HTTPException(403, "현재 약속 방 참가자만 접근할 수 있습니다.")
        return data

    def reset_conditions(transaction, ref, room):
        transaction.delete(ref.collection("recommendations").document("latest"))
        return {"preference_date_revision": room.get("preference_date_revision", 0) + 1}

    @router.put("/rooms/{room_id}/schedule")
    def set_room_schedule(room_id: str, body: RoomScheduleInput, user: User):
        """A room's unconfirmed start date/time, shown to all current members."""
        uid = user["uid"]
        ref = room_ref(room_id)

        @firestore.transactional
        def apply(transaction):
            snap = ref.get(transaction=transaction)
            if not snap.exists:
                raise HTTPException(404, "약속 방을 찾을 수 없습니다.")
            live = snap.to_dict() or {}
            if uid not in live.get("member_uids", []) or live.get("owner_uid") != uid:
                raise HTTPException(403, "약속 일정 설정은 방장만 할 수 있습니다.")
            if live.get("confirmed_appointment"):
                raise HTTPException(409, "확정된 약속은 별도 날짜 변경 기능을 이용하세요.")
            previous = live.get("room_schedule") or {}
            current_version = previous.get("version", 0)
            if body.version != current_version:
                raise HTTPException(409, "약속 일정이 변경되었습니다. 다시 불러오세요.")
            previous_start = previous.get("starts_at")
            new_start = body.starts_at.astimezone(timezone.utc) if body.starts_at else None
            if live.get("requires_future_schedule") and new_start is not None and new_start <= datetime.now(timezone.utc):
                raise HTTPException(409, "새 약속은 현재 시각 이후로 설정해 주세요.")
            if previous_start == new_start:
                return previous or None
            # Retain the version after clearing so a stale device cannot re-add a removed date.
            value = {"starts_at": new_start, "version": current_version + 1}
            previous_day = previous_start.astimezone(KST).date() if previous_start else None
            new_day = new_start.astimezone(KST).date() if new_start else None
            reset = reset_conditions(transaction, ref, live) if previous_day != new_day else {}
            transaction.update(ref, {"room_schedule": value, "updated_at": firestore.SERVER_TIMESTAMP, **reset})
            return value

        return {"room_id": room_id, "schedule": apply(db.transaction())}

    @router.get("/rooms/{room_id}/schedule")
    def get_room_schedule(room_id: str, user: User):
        room = room_for_member(room_id, user["uid"])
        return {"room_id": room_id, "schedule": room.get("room_schedule")}

    @router.get("/calendar/room-appointments")
    def room_calendar(user: User):
        """Read member-visible room dates directly from rooms so leaving removes access."""
        results = db.collection("rooms").where("member_uids", "array_contains", user["uid"]).stream()
        events = []
        for snap in results:
            room = snap.to_dict() or {}
            confirmed = room.get("confirmed_appointment")
            scheduled = room.get("room_schedule") or {}
            start = confirmed.get("starts_at") if confirmed else scheduled.get("starts_at")
            if start is None or not appointment_visible_in_calendar(confirmed, own_history(user['uid'], snap.id)):
                continue
            events.append({
                "id": "meeting:" + snap.id,
                "room_id": snap.id,
                "title": room.get("title") or "새 약속방",
                "starts_at": start,
                "ends_at": confirmed.get("ends_at") if confirmed else None,
                "location": confirmed.get("location", "") if confirmed else "",
                "source": "meeting",
                "status": "confirmed" if confirmed else "scheduled",
                "version": confirmed.get("version") if confirmed else scheduled.get("version"),
            })
        events.sort(key=lambda event: event["starts_at"])
        return {"events": events, "count": len(events)}

    @router.post("/rooms/{room_id}/appointment/confirm")
    def confirm_appointment(room_id: str, body: AppointmentConfirmation, user: User):
        uid = user["uid"]
        room = room_for_member(room_id, uid)
        if room.get("owner_uid") != uid:
            raise HTTPException(403, "약속 확정은 방장만 할 수 있습니다.")
        base_room = room_ref(room_id).get()
        conditions = collect_constraints(room_id, uid)
        rec_ref = room_ref(room_id).collection("recommendations").document("latest")
        recommendation = rec_ref.get()
        if not recommendation.exists:
            raise HTTPException(409, "먼저 AI 추천을 생성하세요.")
        rec = recommendation.to_dict() or {}
        selected_revision = rec.get("recommendation_id") or rec.get("source_revision")
        if rec.get("source_revision") != conditions["source_revision"] or body.recommendation_revision != selected_revision:
            raise HTTPException(409, "추천 조건이 바뀌었습니다. 최신 추천을 확인하세요.")
        plan = rec.get("plan") or {}
        if isinstance(plan.get("date"), date):
            day = plan["date"]
        else:
            try:
                day = date.fromisoformat(str(plan["date"]))
            except (KeyError, ValueError, TypeError):
                raise HTTPException(409, "추천 일정에 날짜가 없습니다.")
        stops = plan.get("stops") or []
        if not stops:
            raise HTTPException(409, "추천 장소와 시간이 없습니다.")
        start_value = str(stops[0].get("start_time", ""))
        end_value = str(stops[-1].get("end_time", ""))
        try:
            starts_at, ends_at = appointment_window(day, start_value, end_value)
        except ValueError:
            raise HTTPException(409, "추천 일정의 시각이 올바르지 않습니다.")
        availability_window = {
            key: plan[key] for key in ("availability_start", "availability_end") if plan.get(key)
        }
        location = str(stops[0].get("name") or stops[0].get("address") or conditions.get("meeting_region") or "")[:240]
        ref = room_ref(room_id)

        @firestore.transactional
        def apply(transaction):
            current = ref.get(transaction=transaction)
            latest = rec_ref.get(transaction=transaction)
            if not current.exists or not latest.exists or current.update_time != base_room.update_time:
                raise HTTPException(409, "약속 방 또는 추천 정보가 변경되었습니다.")
            live = current.to_dict() or {}
            if live.get("requires_future_schedule") and starts_at <= datetime.now(timezone.utc):
                raise HTTPException(409, "새 약속의 코스는 현재 시각 이후여야 합니다.")
            current_rec = latest.to_dict() or {}
            if live.get("owner_uid") != uid or uid not in live.get("member_uids", []):
                raise HTTPException(403, "약속 확정 권한이 없습니다.")
            live_revision = current_rec.get("recommendation_id") or current_rec.get("source_revision")
            if live_revision != selected_revision or current_rec.get("plan") != plan:
                raise HTTPException(409, "AI 추천 결과가 변경되었습니다.")
            previous = live.get("confirmed_appointment")
            if previous is not None:
                if body.version is None or previous.get("version") != body.version:
                    raise HTTPException(409, "이미 확정된 약속입니다. 최신 버전을 확인하세요.")
            elif body.version is not None:
                raise HTTPException(409, "아직 확정된 약속이 없습니다.")
            new_version = max((previous or {}).get("version", 0), live.get("last_confirmation_version", 0)) + 1
            value = {
                "date": day.isoformat(),
                "starts_at": starts_at,
                "ends_at": ends_at,
                "location": location,
                "course": stops,
                "availability_window": availability_window,
                "version": new_version,
                "recommendation_revision": body.recommendation_revision,
                "confirmed_by": uid,
                "additional_notes": (previous or {}).get("additional_notes", ""),
            }
            members = list(live.get("member_uids", []))
            transaction.update(ref, {
                "confirmed_appointment": value,
                "last_confirmation_version": new_version,
                "requires_future_schedule": False,
                "updated_at": firestore.SERVER_TIMESTAMP,
            })
            for member_uid in members:
                transaction.set(own_history(member_uid, room_id), appointment_history_data(room_id, live, value, member_uid))
            return value

        return {"room_id": room_id, "appointment": apply(db.transaction())}

    @router.post("/rooms/{room_id}/appointment/reopen")
    def reopen_appointment(room_id: str, body: AppointmentReopen, user: User):
        """Owner-only: return a confirmed itinerary to editing without a vote.

        Keep an immutable archived snapshot, remove active calendar history,
        and let all members see the reopened draft via the shared room status.
        """
        uid = user["uid"]
        ref = room_ref(room_id)

        @firestore.transactional
        def apply(transaction):
            snap = ref.get(transaction=transaction)
            if not snap.exists:
                raise HTTPException(404, "약속 방을 찾을 수 없습니다.")
            room = snap.to_dict() or {}
            if uid not in room.get("member_uids", []) or room.get("owner_uid") != uid:
                raise HTTPException(403, "약속 확정 취소는 방장만 할 수 있습니다.")
            previous = room.get("confirmed_appointment")
            if not previous:
                raise HTTPException(409, "확정된 약속이 없습니다.")
            if previous.get("version") != body.version:
                raise HTTPException(409, "확정된 약속이 변경되었습니다. 다시 불러오세요.")
            ended = previous["ends_at"] <= datetime.now(timezone.utc)
            histories = [
                (member_uid, own_history(member_uid, room_id))
                for member_uid in room.get("member_uids", [])
            ]
            if ended:
                records = [(member_uid, history.get(transaction=transaction).to_dict() or {})
                           for member_uid, history in histories]
                for member_uid, data in records:
                    if data.get("status") == "active" and data.get("appointment_version") == body.version:
                        transaction.set(own_history(member_uid, f"{room_id}--{body.version}"),
                                        {**data, "room_id": room_id, "status": "archived"})
            archive = ref.collection("confirmation_history").document(str(body.version))
            transaction.set(archive, {
                **previous,
                "reopened_by": uid,
                "reopened_at": firestore.SERVER_TIMESTAMP,
            })
            transaction.update(ref, {
                "confirmed_appointment": None,
                "room_schedule": {
                    "starts_at": None if ended else previous["starts_at"],
                    "version": (room.get("room_schedule") or {}).get("version", 0) + 1,
                },
                "requires_future_schedule": ended,
                **(reset_conditions(transaction, ref, room) if ended else {}),
                "last_confirmation_version": max(
                    room.get("last_confirmation_version", 0), body.version),
                "updated_at": firestore.SERVER_TIMESTAMP,
            })
            for _, history in histories:
                transaction.delete(history)
            return body.version

        return {"room_id": room_id, "status": "reopened", "previous_version": apply(db.transaction())}

    def date_availability(room_id, room, target_date, transaction=None):
        """Read saved preferred dates; these are not explicit votes/consent."""
        desired = target_date.isoformat()
        members = []
        for member_uid in room.get("member_uids", []):
            pref_ref = room_ref(room_id).collection("preferences").document(member_uid)
            snap = pref_ref.get(transaction=transaction)
            available_date = (snap.to_dict() or {}).get("available_date") if snap.exists else None
            available_date = str(available_date) if available_date else None
            if available_date is None:
                state = "missing"
            elif available_date == desired:
                state = "available"
            else:
                state = "different_date"
            members.append({"uid": member_uid, "available_date": available_date, "status": state})
        total = len(members)
        matched = sum(member["status"] == "available" for member in members)
        return {
            "room_id": room_id,
            "date": desired,
            "total_members": total,
            "available_count": matched,
            "all_available": total > 0 and matched == total,
            "members": members,
            "note": "저장된 가능 날짜만 비교합니다. 참가자의 명시적인 날짜 변경 동의는 아닙니다.",
        }

    @router.get("/rooms/{room_id}/appointment/date-availability")
    def check_date_availability(room_id: str, date: date, user: User):
        room = room_for_member(room_id, user["uid"])
        return date_availability(room_id, room, date)

    @router.patch("/rooms/{room_id}/appointment/date")
    def change_date(
        room_id: str,
        body: AppointmentDateChange,
        user: User,
    ):
        uid = user["uid"]
        ref = room_ref(room_id)
        current_room = room_for_member(room_id, uid)
        current_appointment = current_room.get('confirmed_appointment')
        if not current_appointment:
            raise HTTPException(409, '확정된 약속이 없습니다.')
        if current_appointment.get('version') != body.version:
            raise HTTPException(409, '약속 날짜가 다른 곳에서 수정되었습니다.')
        if current_room.get('owner_uid') != uid:
            raise HTTPException(403, '약속 날짜 변경은 방장만 할 수 있습니다.')

        @firestore.transactional
        def apply(transaction):
            snap = ref.get(transaction=transaction)
            if not snap.exists:
                raise HTTPException(404, "약속 방을 찾을 수 없습니다.")
            room = snap.to_dict() or {}
            if uid not in room.get("member_uids", []) or room.get("owner_uid") != uid:
                raise HTTPException(403, "약속 날짜 변경은 방장만 할 수 있습니다.")
            appointment = room.get("confirmed_appointment")
            if not appointment:
                raise HTTPException(409, "확정된 약속이 없습니다.")
            if appointment.get("version") != body.version:
                raise HTTPException(409, "약속 날짜가 다른 곳에서 수정되었습니다.")
            if appointment["ends_at"] <= datetime.now(timezone.utc):
                raise HTTPException(409, "지난 약속의 날짜는 변경할 수 없습니다. 새 약속을 계획해 주세요.")
            old_start = appointment["starts_at"].astimezone(KST)
            old_end = appointment["ends_at"].astimezone(KST)
            if old_start.date() == body.date and (
                body.additional_notes is None or body.additional_notes == appointment.get('additional_notes', '')
            ):
                return appointment
            if old_start.date() != body.date:
                starts_at = datetime.combine(body.date, old_start.time(), tzinfo=KST).astimezone(timezone.utc)
                if starts_at <= datetime.now(timezone.utc):
                    raise HTTPException(409, "새 약속은 현재 시각 이후로 설정해 주세요.")
                schedule = {"starts_at": starts_at, "version": (room.get("room_schedule") or {}).get("version", 0) + 1}
                transaction.update(ref, {
                    "confirmed_appointment": None,
                    "room_schedule": schedule,
                    "last_confirmation_version": max(room.get("last_confirmation_version", 0), body.version),
                    "updated_at": firestore.SERVER_TIMESTAMP,
                    **reset_conditions(transaction, ref, room),
                })
                for member_uid in room.get("member_uids", []):
                    transaction.delete(own_history(member_uid, room_id))
                return None
            course = appointment.get("course")
            if not course:
                latest = ref.collection("recommendations").document("latest").get(transaction=transaction)
                course = _confirmed_course(appointment, latest.to_dict() or {})
            starts_at, ends_at = appointment_window(body.date, old_start.time().isoformat(), old_end.time().isoformat())
            updated = {**appointment, "date": body.date.isoformat(), "starts_at": starts_at, "ends_at": ends_at, "version": body.version + 1, "recommendation_revision": None}
            if course:
                updated["course"] = course
            if body.additional_notes is not None:
                updated['additional_notes'] = body.additional_notes
            transaction.update(ref, {"confirmed_appointment": updated, "updated_at": firestore.SERVER_TIMESTAMP})
            for member_uid in room.get("member_uids", []):
                transaction.set(own_history(member_uid, room_id), appointment_history_data(room_id, room, updated, member_uid))
            return updated

        return {"room_id": room_id, "appointment": apply(db.transaction())}

    @router.get("/rooms/{room_id}/appointment")
    def get_confirmed(room_id: str, user: User):
        room = room_for_member(room_id, user["uid"])
        return {"room_id": room_id, "appointment": room.get("confirmed_appointment")}

    @router.get("/mypage/appointments")
    def my_appointments(user: User):
        query = db.collection("users").document(user["uid"]).collection("appointment_history").limit(200)
        results = []
        for snap in query.stream():
            data = snap.to_dict() or {}
            results.append({"room_id": snap.id, **data})
        results.sort(key=lambda item: item.get("starts_at") or datetime.min.replace(tzinfo=timezone.utc), reverse=True)
        return {"appointments": results, "count": len(results)}

    @router.get("/calendar/confirmed-appointments")
    def my_confirmed_calendar(user: User):
        uid = user["uid"]
        query = db.collection("users").document(uid).collection("appointment_history").limit(200)
        events = []
        for snap in query.stream():
            data = snap.to_dict() or {}
            if data.get("status") != "active":
                continue
            events.append({
                "id": "meeting:" + snap.id,
                "room_id": snap.id,
                "title": data.get("title") or "약속",
                "starts_at": data.get("starts_at"),
                "ends_at": data.get("ends_at"),
                "location": data.get("location", ""),
                "source": "meeting",
                "version": data.get("appointment_version"),
            })
        return {"events": events}

    return router
