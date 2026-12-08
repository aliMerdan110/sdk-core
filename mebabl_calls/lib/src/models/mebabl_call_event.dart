class MebablCallEvent {
  final String eventName;
  final Map<String, dynamic> data;

  const MebablCallEvent({required this.eventName, required this.data});

  String? get callId => data['callId']?.toString();
  String? get userId => data['userId']?.toString();
}
