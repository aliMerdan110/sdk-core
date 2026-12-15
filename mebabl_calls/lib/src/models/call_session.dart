import 'call_participant.dart';

class MebablCallSession {
  final String id;
  final String conversationId;
  final String initiatorAccountId;
  final String callType;
  final String status;
  final String? endReason;
  final DateTime startedAtUtc;
  final DateTime? ringExpiresAtUtc;
  final DateTime? connectedAtUtc;
  final DateTime? endedAtUtc;
  final int? durationSeconds;
  final List<MebablCallParticipant> participants;

  const MebablCallSession({
    required this.id,
    required this.conversationId,
    required this.initiatorAccountId,
    required this.callType,
    required this.status,
    required this.startedAtUtc,
    this.endReason,
    this.ringExpiresAtUtc,
    this.connectedAtUtc,
    this.endedAtUtc,
    this.durationSeconds,
    this.participants = const [],
  });

  bool get isAudio => callType.toLowerCase() == 'audio';
  bool get isVideo => callType.toLowerCase() == 'video';
  bool get isRinging => status.toLowerCase() == 'ringing';
  bool get isActive => status.toLowerCase() == 'active';
  bool get isFinished => const {
    'ended',
    'cancelled',
    'rejected',
    'missed',
  }.contains(status.toLowerCase());

  MebablCallParticipant? participantFor(String accountId) {
    for (final participant in participants) {
      if (participant.accountId.toLowerCase() == accountId.toLowerCase()) {
        return participant;
      }
    }
    return null;
  }

  factory MebablCallSession.fromJson(Object? source) {
    final json = _asMap(source, 'call session');
    final rawParticipants = json['participants'];
    final participants = rawParticipants is List
        ? rawParticipants
              .map(MebablCallParticipant.fromJson)
              .toList(growable: false)
        : const <MebablCallParticipant>[];

    return MebablCallSession(
      id: _requiredString(json, 'id'),
      conversationId: _requiredString(json, 'conversationId'),
      initiatorAccountId: _requiredString(json, 'initiatorAccountId'),
      callType: _requiredString(json, 'callType'),
      status: _requiredString(json, 'status'),
      endReason: json['endReason'] as String?,
      startedAtUtc: _requiredDate(json, 'startedAtUtc'),
      ringExpiresAtUtc: _dateValue(json['ringExpiresAtUtc']),
      connectedAtUtc: _dateValue(json['connectedAtUtc']),
      endedAtUtc: _dateValue(json['endedAtUtc']),
      durationSeconds: _intValue(json['durationSeconds']),
      participants: participants,
    );
  }
}

Map<String, dynamic> _asMap(Object? source, String name) {
  if (source is Map<String, dynamic>) return source;
  if (source is Map) return Map<String, dynamic>.from(source);
  throw FormatException('Invalid $name payload.');
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is String && value.trim().isNotEmpty) return value;
  throw FormatException('The $key field is missing from the call session.');
}

DateTime _requiredDate(Map<String, dynamic> json, String key) {
  final value = _dateValue(json[key]);
  if (value != null) return value;
  throw FormatException(
    'The $key field is missing or invalid in the call session.',
  );
}

DateTime? _dateValue(Object? value) =>
    value is String ? DateTime.tryParse(value)?.toUtc() : null;

int? _intValue(Object? value) =>
    value is num ? value.toInt() : int.tryParse(value?.toString() ?? '');
