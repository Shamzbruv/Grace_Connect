import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:grace_connect/services/grace_rooms_service.dart';

void main() {
  test('Room display uses server flags and never consumes account identities',
      () {
    final m = GraceRoomMessage.fromMap({
      'alias': 'Grace A123',
      'author_id': 'someone',
      'pending': true,
      'mine': false
    });
    expect(m.mine, isFalse);
    expect(m.pending, isTrue);
    expect(m.anonymousName, 'Grace A123');
    final source =
        File('lib/services/grace_rooms_service.dart').readAsStringSync();
    expect(source, contains('grace_participate'));
    expect(source, isNot(contains('grace_room_messages')));
    expect(source, isNot(contains('grace_room_participants')));
    expect(source, isNot(contains('author_id')));
    expect(GraceRoomsService.permanentRooms.length, 10);
  });
}
