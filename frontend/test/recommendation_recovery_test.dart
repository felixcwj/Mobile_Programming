import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:meetsync/services/planit_api.dart';
import 'package:meetsync/services/rooms_controller.dart';

class _TestApi extends PlanitApi {
  _TestApi(Future<http.Response> Function(http.Request) handler)
      : super(baseUrlOverride: 'https://planit.example.com',
          authToken: () async => 'test', client: MockClient(handler));
  @override
  String? get currentUserId => 'owner';
}

http.Response _json(Map<String, dynamic> body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status);

void main() {
  test('reopening a room observes the existing job and never submits another POST', () async {
    var active = true;
    var posts = 0;
    final api = _TestApi((request) async {
      switch (request.url.path) {
        case '/rooms':
          return _json({'rooms': [{
            'room_id': 'r1', 'updated_at': 'same-revision',
            'recommendation_generating': active,
          }]});
        case '/rooms/r1':
          return _json({'owner_uid': 'owner', 'title': 'test',
            'members': [{'uid': 'owner', 'submitted': true}]});
        case '/rooms/r1/preferences/me':
          return _json({'submitted': true, 'preferences': {}});
        case '/calendar/room-appointments':
          return _json({'events': []});
        case '/rooms/r1/recommendation':
          return active
              ? _json({'detail': 'Not ready'}, 404)
              : _json({'recommendation_id': 'finished', 'plan': {
                  'stops': [{'name': 'Cafe', 'activity': 'Coffee', 'start_time': '13:00'}],
                }});
        case '/rooms/r1/recommend':
          posts++;
          return _json({});
        default:
          throw StateError('Unexpected request: ${request.url.path}');
      }
    });
    final controller = RoomsController(rooms: [], api: api);
    addTearDown(controller.dispose);
    await controller.refresh();
    expect(controller.isRecommending('r1'), isTrue);
    expect(controller.isSubmittingRecommendation('r1'), isFalse);
    await controller.recommendRemote('r1');
    expect(posts, 0);
    active = false;
    await controller.refresh(onlyIfChanged: true);
    expect(controller.isRecommending('r1'), isFalse);
    expect(controller.room('r1').course.single.title, 'Cafe');
    expect(posts, 0);
  });
}
