import 'dart:convert';

import 'json_helpers.dart';

/// A Chat attachment record backed by a shared Project MediaAsset.
class MebablChatAttachment {
  final String id;
  final String mediaAssetId;
  final String kind;
  final String? caption;
  final String? fileName;
  final String? contentType;
  final int? sizeBytes;
  final int? durationMilliseconds;
  final List<double> waveform;
  final DateTime? createdAtUtc;

  const MebablChatAttachment({
    required this.id,
    required this.mediaAssetId,
    required this.kind,
    this.caption,
    this.fileName,
    this.contentType,
    this.sizeBytes,
    this.durationMilliseconds,
    this.waveform = const [],
    this.createdAtUtc,
  });

  factory MebablChatAttachment.fromJson(Map<String, dynamic> json) {
    final rawWaveform = json['waveform'] ?? json['waveformJson'];
    List<double> points = const [];
    if (rawWaveform is List) {
      points = rawWaveform
          .whereType<num>()
          .map((value) => value.toDouble())
          .toList(growable: false);
    } else if (rawWaveform is String && rawWaveform.trim().isNotEmpty) {
      final decoded = jsonDecode(rawWaveform);
      if (decoded is! List) {
        throw const FormatException('The attachment waveform is invalid.');
      }
      points = decoded
          .whereType<num>()
          .map((value) => value.toDouble())
          .toList(growable: false);
    }

    return MebablChatAttachment(
      id: requiredString(json, 'id'),
      mediaAssetId: requiredString(json, 'mediaAssetId'),
      kind: optionalString(json, 'kind') ?? 'file',
      caption: optionalString(json, 'caption'),
      fileName: optionalString(json, 'fileName') ?? optionalString(json, 'name'),
      contentType: optionalString(json, 'contentType'),
      sizeBytes: (json['sizeBytes'] ?? json['size']) == null
          ? null
          : intValue(json['sizeBytes'] ?? json['size']),
      durationMilliseconds: json['durationMilliseconds'] == null
          ? null
          : intValue(json['durationMilliseconds']),
      waveform: points,
      createdAtUtc: optionalDateTime(json['createdAtUtc'] ?? json['createdAt']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'mediaAssetId': mediaAssetId,
        'kind': kind,
        'caption': caption,
        'fileName': fileName,
        'contentType': contentType,
        'sizeBytes': sizeBytes,
        'durationMilliseconds': durationMilliseconds,
        'waveform': waveform,
        'createdAtUtc': createdAtUtc?.toIso8601String(),
      };
}
