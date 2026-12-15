import 'dart:typed_data';

/// A streamed response from the Chat attachment content endpoint.
///
/// The byte stream is authorized against the attachment's parent message.
/// Use [contentRange] and [statusCode] when requesting a partial byte range.
class MebablChatAttachmentContent {
  final Stream<Uint8List> stream;
  final String? contentType;
  final int? contentLength;
  final String? contentRange;
  final int statusCode;

  const MebablChatAttachmentContent({
    required this.stream,
    required this.statusCode,
    this.contentType,
    this.contentLength,
    this.contentRange,
  });
}
