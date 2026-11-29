"""Privacy-conscious, shared room subtitle derived from participants' saved tastes.

This function is deterministic: every member sees the same text for the same
Firestore snapshot. No per-view model calls and no personal profile fields in
its response (gender, birthday, MBTI, neighborhood, etc.).
"""
from collections import Counter


_TASTE_KO = {
    'indoor': ('실내 취향이 모인 아지트', '실내파'),
    'outdoor': ('밖에서 즐기는 우리 모임', '야외파'),
    'both': ('안팎으로 즐기는 모임', '다양한 취향'),
}
_TASTE_EN = {
    'indoor': ('Our Cozy Indoor Crew', 'Indoor'),
    'outdoor': ('Our Outdoor Explorers', 'Outdoor'),
    'both': ('Our Mix-and-Match Crew', 'Flexible'),
}


def build_room_identity(member_uids: list[str], profiles: dict, room_preferences: dict) -> dict:
    """Return bilingual group copy; no raw personal profile data is exposed."""
    preferences = []
    for uid in member_uids:
        personal = profiles.get(uid) or {}
        taste = personal.get('preferences') or {}
        if not isinstance(taste, dict):
            taste = {}
        kind = taste.get('activity_preference')
        if kind in _TASTE_KO:
            preferences.append(kind)

    counts = Counter(preferences)
    if not counts:
        category = 'both'
        subtitle_ko, subtitle_en = '우리만의 취향을 담은 약속', 'A Plan Made for Us'
    elif counts['indoor'] > counts['outdoor'] + counts['both']:
        category = 'indoor'
        subtitle_ko, subtitle_en = _TASTE_KO[category][0], _TASTE_EN[category][0]
    elif counts['outdoor'] > counts['indoor'] + counts['both']:
        category = 'outdoor'
        subtitle_ko, subtitle_en = _TASTE_KO[category][0], _TASTE_EN[category][0]
    else:
        category = 'both'
        subtitle_ko, subtitle_en = _TASTE_KO[category][0], _TASTE_EN[category][0]

    # Shared room activity tags are optional additions, not identifying facts.
    activity_counter = Counter()
    for uid in member_uids:
        pref = room_preferences.get(uid) or {}
        raw_activities = pref.get('activities') if isinstance(pref, dict) else None
        activities = raw_activities if isinstance(raw_activities, list) else []
        valid = {item.strip() for item in activities
                 if isinstance(item, str) and 1 <= len(item.strip()) <= 30}
        for item in valid:
            activity_counter[item] += 1
    activities = sorted(activity_counter, key=lambda x: (-activity_counter[x], x))[:2]
    keywords_ko = [_TASTE_KO[category][1], *activities]
    keywords_en = [_TASTE_EN[category][1], *activities]
    return {
        'subtitle': subtitle_ko,
        'subtitle_en': subtitle_en,
        'keywords': keywords_ko,
        'keywords_en': keywords_en,
    }
