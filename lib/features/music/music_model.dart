import '../../core/model.dart';

class MusicLink {
  final String provider, type, mediaId;
  const MusicLink(this.provider, this.type, this.mediaId);
  String get url => provider == 'spotify'
      ? 'https://open.spotify.com/$type/$mediaId'
      : type == 'playlist'
      ? 'https://www.youtube.com/playlist?list=$mediaId'
      : 'https://www.youtube.com/watch?v=$mediaId';
  String get spotifyUri => 'spotify:$type:$mediaId';
  Json toJson() => {
    'provider': provider,
    'mediaType': type,
    'mediaId': mediaId,
    'url': url,
  };
}

MusicLink parseMusicLink(String input) {
  final uri = Uri.tryParse(input.trim());
  if (uri == null ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort ||
      uri.scheme != 'https') {
    throw const FormatException(
      'استخدم رابط HTTPS كاملًا من YouTube أو Spotify.',
    );
  }
  final host = uri.host.toLowerCase();
  final parts = uri.pathSegments.where((p) => p.isNotEmpty).toList();
  if (host == 'open.spotify.com') {
    if (parts.isNotEmpty &&
        RegExp(r'^intl-[a-z-]{2,12}$').hasMatch(parts.first)) {
      parts.removeAt(0);
    }
    if (parts.length == 2 &&
        [
          'track',
          'album',
          'playlist',
          'show',
          'episode',
        ].contains(parts.first) &&
        RegExp(r'^[A-Za-z0-9]{22}$').hasMatch(parts.last)) {
      return MusicLink('spotify', parts.first, parts.last);
    }
  }
  if ([
    'youtube.com',
    'www.youtube.com',
    'm.youtube.com',
    'youtu.be',
    'www.youtu.be',
    'music.youtube.com',
  ].contains(host)) {
    String? id;
    if (host.endsWith('youtu.be') && parts.length == 1) {
      id = parts.first;
    } else if (parts.length == 2 &&
        ['shorts', 'embed', 'live'].contains(parts.first)) {
      id = parts.last;
    } else if (parts.length == 1 && parts.first == 'watch') {
      id = uri.queryParameters['v'];
    }
    if (id != null && RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(id)) {
      return MusicLink('youtube', 'video', id);
    }
    final list = uri.queryParameters['list'];
    if (parts.length == 1 &&
        parts.first == 'playlist' &&
        list != null &&
        RegExp(r'^[A-Za-z0-9_-]{10,100}$').hasMatch(list)) {
      return MusicLink('youtube', 'playlist', list);
    }
  }
  throw const FormatException(
    'أضف رابط فيديو أو قائمة YouTube، أو رابط Spotify كاملًا من open.spotify.com. الروابط المختصرة غير مدعومة.',
  );
}

void validateMusicRecord(Json row) {
  final title = row['title'];
  if (title is! String ||
      title.trim().isEmpty ||
      title.length > 80 ||
      row['url'] is! String) {
    throw const FormatException('رابط موسيقى غير صالح.');
  }
  final parsed = parseMusicLink(row['url'] as String);
  if (parsed.provider != row['provider'] ||
      parsed.type != row['mediaType'] ||
      parsed.mediaId != row['mediaId'] ||
      parsed.url != row['url']) {
    throw const FormatException('مصدر الموسيقى غير متطابق.');
  }
}
