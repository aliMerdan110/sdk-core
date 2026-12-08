/// A reference to an already uploaded, ready Project MediaAsset.
class MebablChatAttachmentInput {
  final String mediaAssetId;
  final String kind;
  final String? caption;
  final int? durationMilliseconds;
  final List<double> waveform;

  const MebablChatAttachmentInput({
    required this.mediaAssetId,
    this.kind = 'file',
    this.caption,
    this.durationMilliseconds,
    this.waveform = const [],
  });

  Map<String, dynamic> toJson() => {
        'mediaAssetId': mediaAssetId,
        'kind': kind,
        if (caption != null) 'caption': caption,
        if (durationMilliseconds != null)
          'durationMilliseconds': durationMilliseconds,
        if (waveform.isNotEmpty) 'waveformJson': _encodeWaveform(waveform),
      };

  static String _encodeWaveform(List<double> values) =>
      '[${values.map((value) => value.toString()).join(',')}]';
}
