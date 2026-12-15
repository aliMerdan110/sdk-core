import 'package:flutter_test/flutter_test.dart';
import 'package:mebabl_calls/mebabl_calls.dart';

void main() {
  group('MebablCallSession', () {
    const callId = '11111111-1111-4111-8111-111111111111';
    const conversationId = '22222222-2222-4222-8222-222222222222';
    const accountId = '33333333-3333-4333-8333-333333333333';

    test('parses a session and Project Account participants', () {
      final call = MebablCallSession.fromJson({
        'id': callId,
        'conversationId': conversationId,
        'initiatorAccountId': accountId,
        'callType': 'video',
        'status': 'Active',
        'startedAtUtc': '2026-11-27T08:30:00Z',
        'connectedAtUtc': '2026-11-27T08:30:05Z',
        'participants': [
          {
            'accountId': accountId,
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
      expect(call.initiatorAccountId, accountId);
      expect(call.participants, hasLength(1));
      expect(call.startedAtUtc.isUtc, isTrue);

      final participant = call.participantFor(accountId.toUpperCase());
      expect(participant, isNotNull);
      expect(participant!.accountId, accountId);
      expect(participant.isJoined, isTrue);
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
          'initiatorAccountId': accountId,
          'callType': 'audio',
          'status': status,
          'startedAtUtc': '2026-11-27T08:30:00Z',
        });

        expect(call.isFinished, isTrue, reason: status);
      }
    });

    test('rejects a session without a canonical initiator account', () {
      expect(
        () => MebablCallSession.fromJson({
          'id': callId,
          'conversationId': conversationId,
          'initiatorUserId': accountId,
          'callType': 'audio',
          'status': 'Ringing',
          'startedAtUtc': '2026-11-27T08:30:00Z',
        }),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('MebablCallHistoryPage', () {
    test('parses a cursor-based page', () {
      final page = MebablCallHistoryPage.fromJson({
        'items': [
          {
            'id': '11111111-1111-4111-8111-111111111111',
            'conversationId': '22222222-2222-4222-8222-222222222222',
            'initiatorAccountId': '33333333-3333-4333-8333-333333333333',
            'callType': 'audio',
            'status': 'Ended',
            'startedAtUtc': '2026-11-27T08:30:00Z',
          },
        ],
        'hasMore': true,
        'nextCursor': 'opaque-cursor',
      });

      expect(page.items, hasLength(1));
      expect(page.hasMore, isTrue);
      expect(page.nextCursor, 'opaque-cursor');
    });

    test('rejects a page claiming more results without a cursor', () {
      expect(
        () => MebablCallHistoryPage.fromJson({
          'items': <Object?>[],
          'hasMore': true,
          'nextCursor': null,
        }),
        throwsA(isA<FormatException>()),
      );
    });

    test('does not report more items on a terminal page', () {
      final page = MebablCallHistoryPage.fromJson({
        'items': <Object?>[],
        'hasMore': false,
        'nextCursor': null,
      });

      expect(page.hasMore, isFalse);
    });

    test('rejects a malformed response without an items array', () {
      expect(
        () => MebablCallHistoryPage.fromJson({'hasMore': false}),
        throwsA(isA<FormatException>()),
      );
    });
  });

  test('MebablCallEvent reads canonical account identifiers', () {
    const event = MebablCallEvent(
      eventName: 'incomingCall',
      data: {
        'callId': '11111111-1111-4111-8111-111111111111',
        'callerAccountId': '33333333-3333-4333-8333-333333333333',
        'participantAccountIds': [
          '33333333-3333-4333-8333-333333333333',
          '44444444-4444-4444-8444-444444444444',
        ],
      },
    );

    expect(event.callId, '11111111-1111-4111-8111-111111111111');
    expect(event.accountId, '33333333-3333-4333-8333-333333333333');
    expect(event.callerAccountId, event.accountId);
    expect(event.participantAccountIds, hasLength(2));
  });

  test('call-signal event exposes Account sender and recipient', () {
    const event = MebablCallEvent(
      eventName: 'callSignal',
      data: {
        'callId': '11111111-1111-4111-8111-111111111111',
        'fromAccountId': '33333333-3333-4333-8333-333333333333',
        'toAccountId': '44444444-4444-4444-8444-444444444444',
        'signalType': 'offer',
        'payload': '{"type":"offer"}',
      },
    );

    expect(event.accountId, event.fromAccountId);
    expect(event.toAccountId, '44444444-4444-4444-8444-444444444444');
    expect(event.signalType, 'offer');
    expect(event.payload, '{"type":"offer"}');
  });
}
