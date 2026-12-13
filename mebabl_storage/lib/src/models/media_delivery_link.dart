/// Short-lived, server-authorized URL for an original or generated media asset.
class MebablMediaDeliveryLink {
  final Uri url;
  final DateTime expiresAtUtc;
  final String deliveryMode;
  final String cacheControl;

  const MebablMediaDeliveryLink({
    required this.url,
    required this.expiresAtUtc,
    required this.deliveryMode,
    required this.cacheControl,
  });

  factory MebablMediaDeliveryLink.fromJson(
    Map<String, dynamic> json, {
    required Uri Function(String value) resolveUrl,
  }) {
    final rawUrl = json['url'] ?? json['Url'];
    final rawExpiry = json['expiresAtUtc'] ?? json['ExpiresAtUtc'];
    final mode = json['deliveryMode'] ?? json['DeliveryMode'];
    final cache = json['cacheControl'] ?? json['CacheControl'];
    if (rawUrl is! String ||
        rawUrl.trim().isEmpty ||
        rawExpiry is! String ||
        mode is! String ||
        cache is! String) {
      throw const FormatException(
        'The media delivery link response is invalid.',
      );
    }
    final expiry = DateTime.tryParse(rawExpiry);
    if (expiry == null) {
      throw const FormatException('The media delivery link expiry is invalid.');
    }
    return MebablMediaDeliveryLink(
      url: resolveUrl(rawUrl),
      expiresAtUtc: expiry.toUtc(),
      deliveryMode: mode,
      cacheControl: cache,
    );
  }
}
