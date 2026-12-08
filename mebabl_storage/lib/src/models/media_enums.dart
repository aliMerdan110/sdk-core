/// Media kind values persisted by Babilo Platform. Numeric values are stable.
enum MebablMediaKind {
  image(1),
  video(2),
  audio(3),
  file(4);

  const MebablMediaKind(this.value);
  final int value;

  static MebablMediaKind fromJson(Object? value) => _enumFromJson(
        value,
        MebablMediaKind.values,
        (item) => item.value,
        'media kind',
      );
}

/// Processing states returned by the Project Media Engine.
enum MebablMediaProcessingStatus {
  pendingUpload(1),
  uploaded(2),
  queued(3),
  processing(4),
  ready(5),
  failed(6),
  rejected(7),
  deletionPending(8);

  const MebablMediaProcessingStatus(this.value);
  final int value;

  bool get isTerminal => this == ready || this == failed || this == rejected || this == deletionPending;

  static MebablMediaProcessingStatus fromJson(Object? value) => _enumFromJson(
        value,
        MebablMediaProcessingStatus.values,
        (item) => item.value,
        'media processing status',
      );
}

/// Access level for a Project media asset.
enum MebablMediaVisibility {
  private(1),
  public(2),
  unlisted(3);

  const MebablMediaVisibility(this.value);
  final int value;

  static MebablMediaVisibility fromJson(Object? value) => _enumFromJson(
        value,
        MebablMediaVisibility.values,
        (item) => item.value,
        'media visibility',
      );
}

/// Generated representations. Values match the backend's persisted enum.
enum MebablMediaVariantKind {
  thumbnail(1),
  preview(2),
  imageSmall(10),
  imageMedium(11),
  imageLarge(12),
  video360p(20),
  video480p(21),
  video720p(22),
  video1080p(23),
  hlsMasterPlaylist(30);

  const MebablMediaVariantKind(this.value);
  final int value;

  static MebablMediaVariantKind fromJson(Object? value) => _enumFromJson(
        value,
        MebablMediaVariantKind.values,
        (item) => item.value,
        'media variant kind',
      );
}

T _enumFromJson<T extends Enum>(
  Object? value,
  List<T> values,
  int Function(T item) numberOf,
  String label,
) {
  if (value is num) {
    for (final item in values) {
      if (numberOf(item) == value.toInt()) return item;
    }
  }
  if (value is String) {
    final normalized = value.trim().toLowerCase().replaceAll('_', '').replaceAll('-', '');
    for (final item in values) {
      if (item.name.toLowerCase() == normalized) return item;
    }
  }
  throw FormatException('The $label value is missing or invalid.');
}
