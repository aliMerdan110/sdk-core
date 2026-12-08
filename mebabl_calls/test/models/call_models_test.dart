import 'package:flutter_test/flutter_test.dart';
import 'package:mebabl_calls/mebabl_calls.dart';

void main() {
  group('MebablCallSession', () {
    test('parses a call and its participant records', () {
      final call = MebablCallSession.fromJson({
        'id': '11111111-1111-4111-8111-111111111111',
        'conversationId': '22222222-2222-4222-8222-222222222222',
        'initiatorUserId': '33333333-3333-4333-8333-333333333333',
        'callType': 'video',
        'status': 'Active',
        'startedAtUtc': '2026-11-27T08:30:00Z',
        'connectedAtUtc': '2026-11-27T08:30:05Z',
        'participants': [
          {
            'userId': '33333333-3333-4333-8333-333333333333',
            'isInitiator': true,
            'status': 'Joined',
            'joinedAtUtc': '2026-11-27T08:30:00Z',
            'isAudioEnabled': true,
            'isVideoEnabled': true,
          },
        ],
      });

      expect(call.isVideo, isTrue);
      expect(call.isActive, isTrue);
      expect(call.participants, hasLength(1));
      expect(
        call.participantFor('33333333-3333-4333-8333-333333333333')?.isJoined,
        isTrue,
      );
      expect(call.startedAtUtc.isUtc, isTrue);
    });

    test('recognizes all terminal call states', () {
      for (final status in ['Ended', 'Cancelled', 'Rejected', 'Missed']) {
        final call = MebablCallSession.fromJson({
          'id': '11111111-1111-4111-8111-111111111111',
          'conversationId': '22222222-2222-4222-8222-222222222222',
          'initiatorUserId': '33333333-3333-4333-8333-333333333333',
          'callType': 'audio',
          'status': status,
          'startedAtUtc': '2026-11-27T08:30:00Z',
        });
        expect(call.isFinished, isTrue, reason: status);
      }
    });
  });

  test('parses the paged call history contract', () {
    final page = MebablCallHistoryPage.fromJson({
      'items': [
        {
          'id': '11111111-1111-4111-8111-111111111111',
          'conversationId': '22222222-2222-4222-8222-222222222222',
          'initiatorUserId': '33333333-3333-4333-8333-333333333333',
          'callType': 'audio',
          'status': 'Ended',
          'startedAtUtc': '2026-11-27T08:30:00Z',
        },
      ],
      'total': 12,
      'offset': 0,
      'limit': 10,
    });

    expect(page.items, hasLength(1));
    expect(page.total, 12);
    expect(page.hasMore, isTrue);
  });
}
