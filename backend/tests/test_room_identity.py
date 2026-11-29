"""The same room's subtitle must be stable, shared, and privacy-safe."""
from room_identity import build_room_identity


def test_indoor_group_subtitle_uses_all_members_mypage_preferences():
    members = ['a', 'b', 'c']
    profiles = {
        'a': {'preferences': {'activity_preference': 'indoor', 'birthday': '2000-01-01', 'gender': 'female'}},
        'b': {'preferences': {'activity_preference': 'indoor'}},
        'c': {'preferences': {'activity_preference': 'indoor'}},
    }
    room_preferences = {'a': {'activities': ['카페', '전시']}, 'b': {'activities': ['카페']}}
    result = build_room_identity(members, profiles, room_preferences)
    assert result['subtitle'] == '실내 취향이 모인 아지트'
    assert result['keywords'][0] == '실내파'
    assert result['keywords'][1] == '카페'
    assert '2000-01-01' not in str(result)
    assert 'female' not in str(result)


def test_subtitle_is_independent_of_requesting_member_and_member_order():
    profiles = {'a': {'preferences': {'activity_preference': 'indoor'}},
                'b': {'preferences': {'activity_preference': 'outdoor'}}}
    conditions = {'a': {'activities': ['전시', '식사']}, 'b': {'activities': ['식사']}}
    forward = build_room_identity(['a', 'b'], profiles, conditions)
    reverse = build_room_identity(['b', 'a'], profiles, conditions)
    assert forward == reverse
    assert forward['subtitle_en']


def test_absent_mypage_preferences_still_generates_shared_placeholder():
    output = build_room_identity(['a', 'b'], {'a': {'nickname': 'A'}}, {})
    assert output['subtitle']
    assert output['keywords']
    assert output['keywords_en']


def test_activities_are_bounded_and_do_not_leak_other_profile_fields():
    profiles = {'a': {'preferences': {'activity_preference': 'outdoor', 'neighborhood': '비공개'}}}
    output = build_room_identity(['a'], profiles, {'a': {'activities': ['산책', '카페', '자전거', '헬스']}})
    assert len(output['keywords']) <= 3
    assert '비공개' not in str(output)
