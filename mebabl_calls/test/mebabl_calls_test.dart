import 'package:flutter_test/flutter_test.dart';
import 'package:mebabl_calls/mebabl_calls.dart';

void main() {
  group('MebablCallSession', () {
    const callId = '11111111-1111-4111-8111-111111111111';
    const conversationId = '22222222-2222-4222-8222-222222222222';
    const userId = '33333333-3333-4333-8333-333333333333';

    test('parses an audio/video session and nested participants', () {
      final call = MebablCallSession.fromJson({
        'id': callId,
        'conversationId': conversationId,
        'initiatorUserId': userId,
        'callType': 'video',
        'status': 'Active',
        'startedAtUtc': '2026-11-27T08:30:00Z',
        'connectedAtUtc': '2026-11-27T08:30:05Z',
        'participants': [
          {
            'userId': userId,
            'isInitiator': true,
            'status': 'Joined',
            'joinedAtUtc': '2026-11-27T08:30:00Z',
            'isAudioEnabled': true,
            'isVideoEnabled': true,
            'lastRoundTripTimeMs': 42.5,
            'lastJitterMs': 3.2,
            'lastPacketLossPercent': 0.5,
          },
        ],
      });

      expect(call.isVideo, isTrue);
      expect(call.isAudio, isFalse);
      expect(call.isActive, isTrue);
      expect(call.participants, hasLength(1));
      expect(call.startedAtUtc.isUtc, isTrue);

      final participant = call.participantFor(userId.toUpperCase());
      expect(participant, isNotNull);
      expect(participant!.isJoined, isTrue);
      expect(participant.isAudioEnabled, isTrue);
      expect(participant.isVideoEnabled, isTrue);
      expect(participant.lastRoundTripTimeMs, 42.5);
      expect(participant.lastJitterMs, 3.2);
      expect(participant.lastPacketLossPercent, 0.5);
    });

    test('recognizes terminal call states case-insensitively', () {
      for (final status in ['Ended', 'Cancelled', 'Rejected', 'Missed']) {
        final call = MebablCallSession.fromJson({
          'id': callId,
          'conversationId': conversationId,
          'initiatorUserId': userId,
          'callType': 'audio',
          'status': status,
          'startedAtUtc': '2026-11-27T08:30:00Z',
        });

        expect(call.isFinished, isTrue, reason: status);
      }
    });

    test('rejects a session without a required identifier', () {
      expect(
        () => MebablCallSession.fromJson({
          'conversationId': conversationId,
          'initiatorUserId': userId,
          'callType': 'audio',
          'status': 'Ringing',
          'startedAtUtc': '2026-11-27T08:30:00Z',
        }),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('MebablCallHistoryPage', () {
    test('parses paging fields and calculates hasMore', () {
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
      expect(page.offset, 0);
      expect(page.limit, 10);
      expect(page.hasMore, isTrue);
    });

    test('does not report more items when the final page is reached', () {
      final page = MebablCallHistoryPage.fromJson({
        'items': <Object?>[],
        'total': 20,
        'offset': 20,
        'limit': 10,
      });

      expect(page.hasMore, isFalse);
    });

    test('rejects a malformed response without an items array', () {
      expect(
        () => MebablCallHistoryPage.fromJson({'total': 0}),
        throwsA(isA<FormatException>()),
      );
    });
  });

  test('MebablCallEvent reads call and user identifiers', () {
    const event = MebablCallEvent(
      eventName: 'incomingCall',
      data: {
        'callId': '11111111-1111-4111-8111-111111111111',
        'userId': '33333333-3333-4333-8333-333333333333',
      },
    );

    expect(event.callId, '11111111-1111-4111-8111-111111111111');
    expect(event.userId, '33333333-3333-4333-8333-333333333333');
  });
}
