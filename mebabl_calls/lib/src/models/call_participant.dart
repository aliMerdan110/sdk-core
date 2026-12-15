class MebablCallParticipant {
  final String accountId;
  final bool isInitiator;
  final String status;
  final DateTime? joinedAtUtc;
  final DateTime? leftAtUtc;
  final bool isAudioEnabled;
  final bool isVideoEnabled;
  final double? lastRoundTripTimeMs;
  final double? lastJitterMs;
  final double? lastPacketLossPercent;
  final DateTime? lastQualityReportedAtUtc;

  const MebablCallParticipant({
    required this.accountId,
    required this.isInitiator,
    required this.status,
    this.joinedAtUtc,
    this.leftAtUtc,
    this.isAudioEnabled = false,
    this.isVideoEnabled = false,
    this.lastRoundTripTimeMs,
    this.lastJitterMs,
    this.lastPacketLossPercent,
    this.lastQualityReportedAtUtc,
  });

  bool get isJoined => status.toLowerCase() == 'joined';

  factory MebablCallParticipant.fromJson(Object? source) {
    final json = _asMap(source, 'call participant');
    return MebablCallParticipant(
      accountId: _requiredString(json, 'accountId'),
      isInitiator: _boolValue(json['isInitiator']),
      status: _stringValue(json['status'], fallback: 'unknown'),
      joinedAtUtc: _dateValue(json['joinedAtUtc']),
      leftAtUtc: _dateValue(json['leftAtUtc']),
      isAudioEnabled: _boolValue(json['isAudioEnabled']),
      isVideoEnabled: _boolValue(json['isVideoEnabled']),
      lastRoundTripTimeMs: _doubleValue(json['lastRoundTripTimeMs']),
      lastJitterMs: _doubleValue(json['lastJitterMs']),
      lastPacketLossPercent: _doubleValue(json['lastPacketLossPercent']),
      lastQualityReportedAtUtc: _dateValue(json['lastQualityReportedAtUtc']),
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
  throw FormatException('The $key field is missing from the call participant.');
}

String _stringValue(Object? value, {required String fallback}) =>
    value is String && value.trim().isNotEmpty ? value : fallback;

bool _boolValue(Object? value) =>
    value == true || value == 1 || value == 'true';

double? _doubleValue(Object? value) =>
    value is num ? value.toDouble() : double.tryParse(value?.toString() ?? '');

DateTime? _dateValue(Object? value) =>
    value is String ? DateTime.tryParse(value)?.toUtc() : null;
