import '../documents/document.dart';

/// One point-in-time view of a document reference.
/// [document] is null when the document does not currently exist. A denied
/// read is emitted as an authorization error rather than an empty snapshot.
class DocumentSnapshot {
  final Document? document;
  final bool isInitial;
  final String? eventId;
  final bool isFromCache;
  final bool hasPendingWrites;

  DocumentSnapshot({
    required this.document,
    required this.isInitial,
    this.eventId,
    bool? isFromCache,
    bool? hasPendingWrites,
  }) : isFromCache = isFromCache ?? document?.isFromCache ?? false,
       hasPendingWrites =
           hasPendingWrites ?? document?.hasPendingWrites ?? false;

  bool get exists => document != null;
  String? get id => document?.id;
  int? get version => document?.version;
  Map<String, dynamic>? get data => document?.data;
}
