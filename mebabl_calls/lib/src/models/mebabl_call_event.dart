/// A typed event emitted by the Calls client.
///
/// [data] retains the complete backend payload so callers can access fields
/// added by newer backend versions without waiting for an SDK model update.
class MebablCallEvent {
  final String eventName;
  final Map<String, dynamic> data;

  const MebablCallEvent({required this.eventName, required this.data});

  String? get callId => _string('callId');

  /// The canonical Project Account identifier associated with this event.
  /// For `incomingCall`, this resolves to the caller account.
  String? get accountId =>
      _string('accountId') ?? _string('callerAccountId') ?? _string('fromAccountId');

  String? get callerAccountId => _string('callerAccountId');
  String? get fromAccountId => _string('fromAccountId');
  String? get toAccountId => _string('toAccountId');

  List<String> get participantAccountIds {
    final value = data['participantAccountIds'];
    if (value is! List) return const [];
    return List<String>.unmodifiable(
      value
          .whereType<String>()
          .map((accountId) => accountId.trim())
          .where((accountId) => accountId.isNotEmpty),
    );
  }
  String? get conversationId => _string('conversationId');
  String? get callType => _string('callType');
  String? get signalType => _string('signalType');
  String? get payload => _string('payload');
  String? get reason => _string('reason');

  DateTime? get occurredAtUtc {
    for (final key in const [
      'startedAtUtc',
      'joinedAtUtc',
      'leftAtUtc',
      'changedAtUtc',
      'sentAtUtc',
      'endedAtUtc',
      'expiredAtUtc',
      'declinedAtUtc',
    ]) {
      final value = data[key];
      if (value is String) {
        final parsed = DateTime.tryParse(value);
        if (parsed != null) return parsed.toUtc();
      }
    }
    return null;
  }

  String? _string(String key) {
    final value = data[key];
    if (value is! String || value.trim().isEmpty) return null;
    return value;
  }
}
