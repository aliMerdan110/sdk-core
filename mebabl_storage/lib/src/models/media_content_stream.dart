import 'dart:typed_data';

/// Streaming response for large Project Media downloads.
class MebablMediaContentStream {
  final Stream<Uint8List> stream;
  final String? contentType;
  final int? contentLength;
  final String? contentRange;
  final int statusCode;

  const MebablMediaContentStream({
    required this.stream,
    required this.statusCode,
    this.contentType,
    this.contentLength,
    this.contentRange,
  });
}
