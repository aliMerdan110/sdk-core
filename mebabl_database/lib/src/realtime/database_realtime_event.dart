/// A metadata-only notification emitted after a document mutation commits.
/// The payload intentionally never contains document data; consumers re-read
/// through Database REST so the current Security Rules are applied.
class DatabaseRealtimeEvent {
  final String type;
  final String? eventId;
  final String? projectId;
  final String? collectionId;
  final String? collectionCode;
  final String? documentId;
  final int? version;
  final String? changeType;
  final String? subscriptionId;

  const DatabaseRealtimeEvent({
    required this.type,
    this.eventId,
    this.projectId,
    this.collectionId,
    this.collectionCode,
    this.documentId,
    this.version,
    this.changeType,
    this.subscriptionId,
  });

  factory DatabaseRealtimeEvent.fromJson(
    String type,
    Map<String, dynamic> json,
  ) {
    final version = json['version'];
    if (version != null && (version is! int || version < 1)) {
      throw const FormatException('Realtime event version is invalid.');
    }

    return DatabaseRealtimeEvent(
      type: type,
      eventId: _optionalString(json, 'eventId'),
      projectId: _optionalString(json, 'projectId'),
      collectionId: _optionalString(json, 'collectionId'),
      collectionCode: _optionalString(json, 'collectionCode'),
      documentId: _optionalString(json, 'documentId'),
      version: version as int?,
      changeType: _optionalString(json, 'changeType'),
      subscriptionId: _optionalString(json, 'subscriptionId'),
    );
  }

  static String? _optionalString(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value == null) return null;
    if (value is! String) {
      throw FormatException('Realtime event $key must be a string or null.');
    }
    return value;
  }
}
