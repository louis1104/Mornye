import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:mornye/models/track.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('WebPlaylistImporter');

/// A playlist or album read from a public web page: its name, cover and the
/// songs as text rows, to be matched to downloadable tracks afterwards.
class WebPlaylist {
  const WebPlaylist({required this.name, required this.tracks, this.coverUrl});
  final String name;
  final String? coverUrl;
  final List<Track> tracks;
}

typedef WebGet = Future<String?> Function(Uri url);

/// Reads the song list of a public playlist link that no extension handles.
/// Only titles and artists come back, which is all a match needs.
class WebPlaylistImporter {
  WebPlaylistImporter({WebGet? get}) : _get = get ?? _defaultGet;

  final WebGet _get;

  static final _spotify = RegExp(
    r'open\.spotify\.com/(?:intl-[a-z]+/)?(?:embed/)?(playlist|album)/'
    r'([A-Za-z0-9]{22})',
  );
  static final _deezer = RegExp(
    r'deezer\.com/(?:[a-z]{2}/)?(playlist|album)/(\d+)',
  );

  /// Whether [url] looks like a link this importer can read.
  static bool canHandle(String url) =>
      _spotify.hasMatch(url) || _deezer.hasMatch(url);

  Future<WebPlaylist?> fetch(String url) async {
    try {
      final spotify = _spotify.firstMatch(url);
      if (spotify != null) {
        return await _fromSpotify(spotify.group(1)!, spotify.group(2)!);
      }
      final deezer = _deezer.firstMatch(url);
      if (deezer != null) {
        return await _fromDeezer(deezer.group(1)!, deezer.group(2)!);
      }
    } on Object catch (error) {
      _log.w('Could not read $url: $error');
    }
    return null;
  }

  Future<WebPlaylist?> _fromSpotify(String kind, String id) async {
    final page = await _get(
      Uri.parse('https://open.spotify.com/embed/$kind/$id'),
    );
    return page == null ? null : parseSpotifyEmbed(page);
  }

  /// The playlist inside a Spotify embed page, or null when the page holds
  /// no song list. The list is what the page shows, usually the first 100.
  static WebPlaylist? parseSpotifyEmbed(String html) {
    final match = RegExp(
      r'<script[^>]*id="__NEXT_DATA__"[^>]*>(.*?)</script>',
      dotAll: true,
    ).firstMatch(html);
    if (match == null) return null;
    final Object? data;
    try {
      data = jsonDecode(match.group(1)!);
    } on FormatException {
      return null;
    }
    final entity = _findEntity(data, 0);
    if (entity == null) return null;
    final rows = <Track>[];
    for (final item in entity['trackList'] as List) {
      if (item is! Map) continue;
      final title = (item['title'] ?? '').toString().trim();
      if (title.isEmpty) continue;
      final ms = item['duration'];
      rows.add(
        _row(
          title,
          (item['subtitle'] ?? '').toString(),
          ms is num ? (ms / 1000).round() : 0,
        ),
      );
    }
    if (rows.isEmpty) return null;
    return WebPlaylist(
      name: (entity['name'] ?? entity['title'] ?? '').toString(),
      coverUrl: _coverOf(entity),
      tracks: rows,
    );
  }

  static Map<dynamic, dynamic>? _findEntity(Object? node, int depth) {
    if (depth > 8) return null;
    if (node is Map) {
      if (node['trackList'] is List) return node;
      for (final value in node.values) {
        final found = _findEntity(value, depth + 1);
        if (found != null) return found;
      }
    } else if (node is List) {
      for (final value in node) {
        final found = _findEntity(value, depth + 1);
        if (found != null) return found;
      }
    }
    return null;
  }

  static String? _coverOf(Map<dynamic, dynamic> entity) {
    final art = entity['coverArt'];
    if (art is Map && art['extractedColors'] == null) {
      final sources = art['sources'];
      if (sources is List && sources.isNotEmpty && sources.first is Map) {
        final url = (sources.first as Map)['url'];
        if (url is String && url.startsWith('http')) return url;
      }
    }
    return null;
  }

  Future<WebPlaylist?> _fromDeezer(String kind, String id) async {
    final head = await _get(Uri.parse('https://api.deezer.com/$kind/$id'));
    if (head == null) return null;
    final meta = jsonDecode(head);
    if (meta is! Map || meta['error'] != null) return null;
    final rows = <Track>[];
    for (var index = 0; index < 2000; index += 100) {
      final page = await _get(
        Uri.parse('https://api.deezer.com/$kind/$id/tracks?index=$index'),
      );
      if (page == null) break;
      final body = jsonDecode(page);
      final data = body is Map ? body['data'] : null;
      if (data is! List || data.isEmpty) break;
      for (final item in data) {
        if (item is! Map) continue;
        final title = (item['title'] ?? '').toString().trim();
        if (title.isEmpty) continue;
        final artist = item['artist'] is Map
            ? (item['artist'] as Map)['name']
            : null;
        final album = item['album'] is Map
            ? (item['album'] as Map)['title']
            : null;
        final seconds = item['duration'];
        rows.add(
          _row(
            title,
            (artist ?? '').toString(),
            seconds is num ? seconds.round() : 0,
            album: (album ?? '').toString(),
          ),
        );
      }
      if (body is Map && body['next'] == null) break;
    }
    if (rows.isEmpty) return null;
    final cover = meta['picture_xl'] ?? meta['cover_xl'];
    return WebPlaylist(
      name: (meta['title'] ?? '').toString(),
      coverUrl: cover is String && cover.startsWith('http') ? cover : null,
      tracks: rows,
    );
  }

  static Track _row(
    String title,
    String artist,
    int seconds, {
    String album = '',
  }) => Track(
    id: '',
    name: title,
    artistName: artist,
    albumName: album,
    duration: seconds,
  );

  static Future<String?> _defaultGet(Uri url) async {
    final response = await http
        .get(url, headers: const {'Accept-Language': 'en'})
        .timeout(const Duration(seconds: 20));
    return response.statusCode == 200 ? response.body : null;
  }
}
