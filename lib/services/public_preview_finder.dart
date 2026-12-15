import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/name_fold.dart';
import 'package:mornye/utils/song_match.dart';

final _log = AppLogger('PublicPreviewFinder');

/// Reads a web address; the body of the answer, or null when it failed.
typedef PreviewHttpGet = Future<String?> Function(Uri url);

/// One public catalogue that offers a short preview of a song without an
/// account or an extension.
class _Catalogue {
  const _Catalogue({
    required this.search,
    required this.rows,
    required this.title,
    required this.artist,
    required this.album,
    required this.preview,
    this.byIsrc,
  });

  /// The search address for a typed [term].
  final Uri Function(String term) search;

  /// The address that finds a recording from its ISRC, if there is one.
  final Uri Function(String isrc)? byIsrc;

  /// The listings of a decoded answer.
  final List<Map<String, dynamic>> Function(Object? json) rows;
  final String Function(Map<String, dynamic> row) title;
  final String Function(Map<String, dynamic> row) artist;
  final String Function(Map<String, dynamic> row) album;
  final String Function(Map<String, dynamic> row) preview;
}

String _text(Object? value) => value?.toString().trim() ?? '';

List<Map<String, dynamic>> _maps(Object? list) => [
  if (list is List)
    for (final entry in list)
      if (entry is Map) Map<String, dynamic>.from(entry),
];

Map<String, dynamic> _map(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : const {};

final _catalogues = <_Catalogue>[
  _Catalogue(
    search: (term) => Uri.https('api.deezer.com', '/search', {
      'q': term,
      'limit': '15',
    }),
    byIsrc: (isrc) => Uri.https('api.deezer.com', '/track/isrc:$isrc'),
    rows: (json) => json is Map && json['data'] != null
        ? _maps(json['data'])
        : json is Map && json['preview'] != null
        ? [Map<String, dynamic>.from(json)]
        : const [],
    title: (row) => _text(row['title']),
    artist: (row) => _text(_map(row['artist'])['name']),
    album: (row) => _text(_map(row['album'])['title']),
    preview: (row) => _text(row['preview']),
  ),
  _Catalogue(
    search: (term) => Uri.https('itunes.apple.com', '/search', {
      'term': term,
      'entity': 'song',
      'limit': '15',
    }),
    rows: (json) => json is Map ? _maps(json['results']) : const [],
    title: (row) => _text(row['trackName']),
    artist: (row) => _text(row['artistName']),
    album: (row) => _text(row['collectionName']),
    preview: (row) => _text(row['previewUrl']),
  ),
];

Future<String?> _defaultGet(Uri url) async {
  try {
    final response = await http
        .get(url, headers: const {'Accept': 'application/json'})
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) return null;
    return utf8.decode(response.bodyBytes, allowMalformed: true);
  } catch (error) {
    _log.d('Preview lookup failed: $error');
    return null;
  }
}

/// Finds a short preview of a song or an album in public catalogues, as a
/// last resort when no extension offers one. A listing counts only when it is
/// the same recording (same ISRC, or same title and a common artist), so a
/// cover or a namesake never lends its preview.
class PublicPreviewFinder {
  PublicPreviewFinder({PreviewHttpGet? get}) : _get = get ?? _defaultGet;

  final PreviewHttpGet _get;

  /// The preview link of the song, or null when no catalogue has it. Throws
  /// when no catalogue could be reached, so the lookup can be tried again.
  Future<String?> findSong({
    required String title,
    required String artist,
    String? isrc,
  }) async {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) return null;
    final lookups = [
      for (final catalogue in _catalogues)
        _askCatalogue(
          catalogue,
          (row) => isSameSong(
            title: cleanTitle,
            artist: artist,
            otherTitle: catalogue.title(row),
            otherArtist: catalogue.artist(row),
          ),
          terms: [
            '$artist $cleanTitle'.trim(),
            if (artist.trim().isNotEmpty) cleanTitle,
          ],
          isrc: isrc,
        ),
    ];
    return _firstFound(lookups);
  }

  /// The preview link of a song of the album, or null. Throws when no
  /// catalogue could be reached.
  Future<String?> findAlbum({
    required String album,
    required String artist,
  }) async {
    final wanted = foldedSongTitle(album);
    if (wanted.isEmpty) return null;
    final lookups = [
      for (final catalogue in _catalogues)
        _askCatalogue(
          catalogue,
          (row) =>
              foldedSongTitle(catalogue.album(row)) == wanted &&
              (artist.trim().isEmpty ||
                  artistsOverlap(artist, catalogue.artist(row))),
          terms: ['$artist $album'.trim()],
        ),
    ];
    return _firstFound(lookups);
  }

  /// The first link, in catalogue order. All lookups run at once; an
  /// unreachable catalogue only counts when none answered.
  Future<String?> _firstFound(List<Future<_Answer>> lookups) async {
    var answered = false;
    for (final lookup in lookups) {
      final answer = await lookup;
      if (answer.link != null) return answer.link;
      answered = answered || answer.reached;
    }
    if (!answered) throw StateError('No preview catalogue could be reached');
    return null;
  }

  Future<_Answer> _askCatalogue(
    _Catalogue catalogue,
    bool Function(Map<String, dynamic> row) accepts, {
    required List<String> terms,
    String? isrc,
  }) async {
    var reached = false;
    try {
      final code = isrc?.trim().toUpperCase() ?? '';
      final byIsrc = catalogue.byIsrc;
      if (code.isNotEmpty && byIsrc != null) {
        // The same recording by definition: no title check needed.
        final body = await _get(byIsrc(code));
        if (body != null) {
          reached = true;
          for (final row in catalogue.rows(_decode(body))) {
            final link = catalogue.preview(row);
            if (_isLink(link)) return (link: link, reached: true);
          }
        }
      }
      for (final term in terms) {
        if (term.isEmpty) continue;
        final body = await _get(catalogue.search(term));
        if (body == null) continue;
        reached = true;
        for (final row in catalogue.rows(_decode(body))) {
          final link = catalogue.preview(row);
          if (_isLink(link) && accepts(row)) {
            return (link: link, reached: true);
          }
        }
      }
    } catch (error) {
      _log.d('Catalogue lookup failed: $error');
    }
    return (link: null, reached: reached);
  }

  Object? _decode(String body) {
    try {
      return jsonDecode(body);
    } catch (_) {
      return null;
    }
  }

  bool _isLink(String link) {
    final scheme = Uri.tryParse(link)?.scheme;
    return scheme == 'https' || scheme == 'http';
  }
}

/// What one catalogue said: a link, and whether it could be reached at all.
typedef _Answer = ({String? link, bool reached});
