import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mebabl_chat/mebabl_chat.dart';

void main() {
  group('MebablChatMessage', () {
    test('parses the current backend message DTO', () {
      final message = MebablChatMessage.fromJson({
        'id': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
        'conversationId': 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
        'senderAccountId': 'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
        'clientMessageId': 'dddddddd-dddd-4ddd-8ddd-dddddddddddd',
        'sequence': 12,
        'messageType': 'text',
        'content': 'Hello',
        'createdAt': '2026-11-23T10:00:00Z',
        'replyToMessageId': null,
        'threadRootMessageId': null,
        'isEdited': false,
        'isDeleted': false,
      });

      expect(message.sequence, 12);
      expect(message.type, 'text');
      expect(message.content, 'Hello');
      expect(message.createdAtUtc.isUtc, isTrue);
      expect(message.attachments, isEmpty);
    });
  });

  group('MebablChatAttachmentContent', () {
    test('exposes streamed content metadata for partial responses', () {
      final content = MebablChatAttachmentContent(
        stream: Stream.value(Uint8List.fromList([1, 2, 3])),
        contentType: 'image/webp',
        contentLength: 3,
        contentRange: 'bytes 0-2/10',
        statusCode: 206,
      );

      expect(content.contentType, 'image/webp');
      expect(content.contentLength, 3);
      expect(content.contentRange, 'bytes 0-2/10');
      expect(content.statusCode, 206);
    });
  });

  group('MebablChatService', () {
    test('generates a UUID client message id', () {
      final id = MebablChatService.createClientMessageId();
      expect(
        RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ).hasMatch(id),
        isTrue,
      );
    });
  });

  group('Backend contract models', () {
    test('parses the Project Account inbox cursor-page envelope', () {
      final page = MebablChatConversationPage.fromJson({
        'hasMore': true,
        'nextCursor': 'opaque-next-cursor',
        'items': [
        {
          'id': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
          'title': null,
          'isGroup': false,
          'createdAt': '2026-11-23T10:00:00Z',
          'participantIds': [
            'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
            'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
          ],
          'lastReadAt': null,
          'lastReadMessageId': null,
          'lastMessageSequence': 8,
          'lastEventSequence': 13,
          'lastDeliveredSequence': 8,
          'lastReadSequence': 7,
          'unreadCount': 1,
        },
        ],
      });

      expect(page.hasMore, isTrue);
      expect(page.nextCursor, 'opaque-next-cursor');
      expect(page.items.single.isGroup, isFalse);
      expect(page.items.single.participantIds, hasLength(2));
      expect(page.items.single.lastSequence, 8);
      expect(page.items.single.lastEventSequence, 13);
      expect(page.items.single.unreadCount, 1);
    });

    test('parses the CreateConversationResponse shape', () {
      final conversation = MebablChatConversation.fromJson({
        'id': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
        'title': 'Team',
        'isGroup': true,
        'createdAt': '2026-11-23T10:00:00Z',
        'lastMessageSequence': 4,
        'lastEventSequence': 7,
      });

      expect(conversation.isGroup, isTrue);
      expect(conversation.lastEventSequence, 7);
      expect(conversation.title, 'Team');
      expect(conversation.participantIds, isEmpty);
    });

    test('parses sequence-based message page and snapshot', () {
      final page = MebablChatMessagePage.fromJson({
        'conversationId': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
        'latestSequence': 25,
        'hasMore': true,
        'nextBeforeSequence': 10,
        'items': [
          {
            'id': 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
            'conversationId': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
            'senderAccountId': 'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
            'content': 'Page item',
            'messageType': 'text',
            'isEdited': false,
            'editedAt': null,
            'createdAt': '2026-11-23T10:00:00Z',
            'sequence': 10,
            'clientMessageId': null,
            'replyToMessageId': null,
            'threadRootMessageId': null,
            'isDeleted': false,
          },
        ],
      });

      expect(page.snapshotSequence, 25);
      expect(page.hasMore, isTrue);
      expect(page.nextBeforeSequence, 10);
      expect(page.items.single.content, 'Page item');
    });

    test('parses sync items with conversation ID inherited from response', () {
      final sync = MebablChatMessageSyncPage.fromJson({
        'conversationId': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
        'requestedAfterEventSequence': 10,
        'latestEventSequence': 11,
        'nextAfterEventSequence': 11,
        'hasMore': false,
        'cursorAhead': false,
        'items': [
          {
            'id': 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
            'sequence': 5,
            'eventSequence': 11,
            'senderAccountId': 'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
            'clientMessageId': null,
            'content': 'Hello',
            'messageType': 'text',
            'isEdited': false,
            'isDeleted': false,
            'createdAt': '2026-11-23T10:00:00Z',
            'updatedAt': null,
            'deletedAt': null,
          },
        ],
      });

      expect(sync.nextEventSequence, 11);
      expect(
        sync.messages.single.conversationId,
        'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
      );
      expect(sync.messages.single.sequence, 5);
    });

    test('preserves deleted message tombstones in sync responses', () {
      final sync = MebablChatMessageSyncPage.fromJson({
        'conversationId': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
        'nextAfterEventSequence': 12,
        'items': [
          {
            'id': 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
            'sequence': 5,
            'eventSequence': 12,
            'senderAccountId': 'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
            'content': '',
            'messageType': 'text',
            'isEdited': false,
            'isDeleted': true,
            'createdAt': '2026-11-23T10:00:00Z',
          },
        ],
      });

      expect(sync.messages, isEmpty);
      expect(sync.deletedMessageIds, contains('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'));
      expect(sync.nextEventSequence, 12);
    });

    test('parses explicit and inferred message read receipts', () {
      final read = MebablChatMessageRead.fromJson({
        'id': null,
        'messageId': 'dddddddd-dddd-4ddd-8ddd-dddddddddddd',
        'accountId': 'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
        'readAt': '2026-11-23T11:00:00Z',
        'isInferredFromConversationCursor': true,
      });

      expect(read.id, isNull);
      expect(read.readAtUtc.isUtc, isTrue);
      expect(read.isInferredFromConversationCursor, isTrue);
    });

    test('parses inbox participant summaries and latest message previews', () {
      final conversation = MebablChatConversation.fromJson({
        'id': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
        'title': null,
        'isGroup': false,
        'createdAt': '2026-11-23T10:00:00Z',
        'participantIds': [
          'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
          'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
        ],
        'participants': [
          {
            'accountId': 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
            'username': 'sam',
            'displayName': 'Sam',
            'avatarUrl': 'https://cdn.example.test/sam.jpg',
            'isAdmin': true,
          },
          {
            'accountId': 'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
            'username': 'lee',
            'displayName': 'Lee',
            'avatarUrl': null,
            'isAdmin': false,
          },
        ],
        'lastMessageAtUtc': '2026-11-23T11:00:00Z',
        'lastMessage': {
          'id': 'dddddddd-dddd-4ddd-8ddd-dddddddddddd',
          'conversationId': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
          'senderAccountId': 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
          'content': 'See you soon',
          'messageType': 'text',
          'sequence': 9,
          'createdAt': '2026-11-23T11:00:00Z',
        },
      });

      expect(conversation.participants.first.displayName, 'Sam');
      expect(conversation.participants.first.role, 'admin');
      expect(conversation.lastMessage?.content, 'See you soon');
      expect(conversation.lastMessageAtUtc, isNotNull);
    });
  });

  group('RealtimeHub contract', () {
    test('parses named SignalR events with direct backend payloads', () {
      final event = MebablChatRealtimeEvent.fromSignalRArguments(
        [
          {
            'id': 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
            'conversationId': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
            'sequence': 10,
            'lastEventSequence': 12,
          },
        ],
        eventName: 'messageDeleted',
      );

      expect(event.eventName, 'messageDeleted');
      expect(event.conversationId, 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
      expect(event.data['id'], 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
    });
  });

  group('Project Media attachment contract', () {
    test('parses a chat attachment from the current backend DTO', () {
      final attachment = MebablChatAttachment.fromJson({
        'id': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
        'messageId': 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
        'mediaAssetId': 'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
        'caption': 'Product photo',
        'kind': 'image',
        'contentType': 'image/webp',
        'fileName': 'product.webp',
        'size': 2048,
        'durationMilliseconds': null,
        'waveformJson': null,
        'createdAt': '2026-12-08T10:00:00Z',
      });

      expect(
        attachment.mediaAssetId,
        'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
      );
      expect(attachment.fileName, 'product.webp');
      expect(attachment.sizeBytes, 2048);
      expect(attachment.createdAtUtc?.isUtc, isTrue);
    });

    test('parses voice waveform JSON returned as a string', () {
      final attachment = MebablChatAttachment.fromJson({
        'id': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
        'mediaAssetId': 'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
        'kind': 'voice',
        'waveformJson': '[0.1,0.5,0.9]',
      });

      expect(attachment.waveform, [0.1, 0.5, 0.9]);
    });

    test('serializes new attachment inputs using MediaAssetId only', () {
      const input = MebablChatAttachmentInput(
        mediaAssetId: 'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
        kind: 'image',
        caption: 'Product photo',
      );

      final json = input.toJson();

      expect(json['mediaAssetId'], input.mediaAssetId);
      expect(json.containsKey('storedFileId'), isFalse);
      expect(json.containsKey('bucketId'), isFalse);
      expect(json.containsKey('storageKey'), isFalse);
      expect(json.containsKey('providerKey'), isFalse);
    });
  });

}
