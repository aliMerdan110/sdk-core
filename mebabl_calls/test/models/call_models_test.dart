import 'package:flutter_test/flutter_test.dart';
import 'package:mebabl_calls/mebabl_calls.dart';

void main() {
  group('MebablCallSession', () {
    const callId = '11111111-1111-4111-8111-111111111111';
    const conversationId = '22222222-2222-4222-8222-222222222222';
    const accountId = '33333333-3333-4333-8333-333333333333';

    test('parses canonical Project Account identity', () {
      final call = MebablCallSession.fromJson({
        'id': callId,
        'conversationId': conversationId,
        'initiatorAccountId': accountId,
        'callType': 'video',
        'status': 'Active',
        'startedAtUtc': '2026-11-27T08:30:00Z',
        'participants': [
          {
            'accountId': accountId,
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
      expect(call.initiatorAccountId, accountId);
      expect(call.participantFor(accountId)?.isJoined, isTrue);
      expect(call.startedAtUtc.isUtc, isTrue);
    });

    test('rejects legacy Application User identity fields', () {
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
  });

  group('MebablCallHistoryPage', () {
    const callId = '11111111-1111-4111-8111-111111111111';
    const conversationId = '22222222-2222-4222-8222-222222222222';
    const accountId = '33333333-3333-4333-8333-333333333333';

    test('parses cursor-based history', () {
      final page = MebablCallHistoryPage.fromJson({
        'items': [
          {
            'id': callId,
            'conversationId': conversationId,
            'initiatorAccountId': accountId,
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

    test('preserves opaque cursor exactly without trimming', () {
      const cursor = '  opaque-cursor==  ';
      final page = MebablCallHistoryPage.fromJson({
        'items': <Object?>[],
        'hasMore': true,
        'nextCursor': cursor,
      });

      expect(page.nextCursor, cursor);
    });

    test('rejects more-results response without a cursor', () {
      expect(
        () => MebablCallHistoryPage.fromJson({
          'items': <Object?>[],
          'hasMore': true,
          'nextCursor': null,
        }),
        throwsA(isA<FormatException>()),
      );
    });

    test('does not report more results for a terminal page', () {
      final page = MebablCallHistoryPage.fromJson({
        'items': <Object?>[],
        'hasMore': false,
        'nextCursor': null,
      });

      expect(page.hasMore, isFalse);
    });
  });
}
