import '../models/immich_models.dart';

/// Builds Immich media URLs and supplies the auth headers to fetch them.
/// Two implementations: [ImmichService] (x-api-key, for normal browsing) and
/// [BearerMediaSource] (session token, for Locked Folder assets).
abstract class MediaSource {
  String thumbUrl(String assetId);
  String previewUrl(String assetId);
  String originalUrl(String assetId);
  String videoUrl(String assetId);
  Map<String, String> get authHeaders;
}

/// The image to show a photo by, full screen.
extension ShownImage on MediaSource {
  /// Immich's preview, sized for a screen, for almost every photo. A GIF's
  /// preview is a still of its first frame, so a GIF is shown from its
  /// original file, which plays.
  String shownUrl(Asset a) => a.isGif ? originalUrl(a.id) : previewUrl(a.id);

  /// Where to go when [shownUrl] fails: the original for a photo, and the
  /// still preview for a GIF, which is better than nothing.
  String shownFallbackUrl(Asset a) =>
      a.isGif ? previewUrl(a.id) : originalUrl(a.id);
}

/// URL builders shared by both auth modes.
mixin ImmichUrls {
  String get baseUrl;

  String thumbUrl(String id) =>
      '$baseUrl/api/assets/$id/thumbnail?size=thumbnail';
  String previewUrl(String id) =>
      '$baseUrl/api/assets/$id/thumbnail?size=preview';
  String originalUrl(String id) => '$baseUrl/api/assets/$id/original';
  String videoUrl(String id) => '$baseUrl/api/assets/$id/video/playback';
}

/// Media source authenticated with a session Bearer token (Locked Folder).
class BearerMediaSource with ImmichUrls implements MediaSource {
  @override
  final String baseUrl;
  final String token;
  BearerMediaSource(this.baseUrl, this.token);

  @override
  Map<String, String> get authHeaders => {'Authorization': 'Bearer $token'};
}
