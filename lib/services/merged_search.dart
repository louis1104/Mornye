import 'package:mornye/models/track.dart';
import 'package:mornye/utils/name_fold.dart';
import 'package:mornye/utils/song_match.dart';

/// What one source answered to a search, in its own order.
typedef SourceAnswer = ({String sourceId, List<Track> tracks});

/// Several sources' answers to one search, as one list: listings that do not
/// answer what was typed are dropped, the same song, album or artist found in
/// several sources is shown once, and what is left is ranked so that no
/// source floods the top.
class MergedSearch {
  const MergedSearch._();

  /// A listing must contain at least this share of the typed words.
  static const minimumPlausibility = 0.66;

  /// How much each place down a source's own list costs a listing.
  static const _rankPenalty = 0.02;

  /// Most listings of one kind kept.
  static const _perKind = 40;

  /// The merged listings for [query]. [answers] come in the order of the
  /// sources' priority: on a tie, the earlier source wins.
  static List<Track> merge(String query, List<SourceAnswer> answers) {
    final candidates = <_Candidate>[];
    for (var order = 0; order < answers.length; order++) {
      final tracks = answers[order].tracks;
      for (var rank = 0; rank < tracks.length; rank++) {
        candidates.add(_Candidate.of(query, tracks[rank], order, rank));
      }
    }
    if (candidates.isEmpty) return const [];

    final plausible = candidates
        .where((c) => c.plausibility >= minimumPlausibility)
        .toList();
    // A search no source answered plausibly still shows its best guesses
    // rather than an empty page.
    final pool = plausible.isNotEmpty
        ? plausible
        : (candidates.toList()
                ..sort((a, b) => b.plausibility.compareTo(a.plausibility)))
              .take(20)
              .toList();

    final unique = <String, _Candidate>{};
    final keyOfCode = <String, String>{};
    for (final candidate in pool) {
      // A shared recording code joins listings the titles would keep apart.
      var key = candidate.key;
      final code = candidate.isrc;
      if (code.isNotEmpty) key = keyOfCode.putIfAbsent(code, () => key);
      final kept = unique[key];
      if (kept == null) {
        unique[key] = candidate;
        continue;
      }
      final better = candidate.score > kept.score ? candidate : kept;
      final other = identical(better, candidate) ? kept : candidate;
      unique[key] = better.withDetailsOf(other);
    }

    final ranked = unique.values.toList()
      ..sort((a, b) {
        final byScore = b.score.compareTo(a.score);
        return byScore != 0 ? byScore : a.order.compareTo(b.order);
      });

    final perKind = <String, int>{};
    final result = <Track>[];
    for (final candidate in ranked) {
      final kind = candidate.track.itemType ?? 'track';
      final count = perKind[kind] ?? 0;
      if (count >= _perKind) continue;
      perKind[kind] = count + 1;
      result.add(candidate.track);
    }
    return result;
  }
}

class _Candidate {
  _Candidate({
    required this.track,
    required this.key,
    required this.plausibility,
    required this.score,
    required this.order,
  });

  factory _Candidate.of(String query, Track track, int order, int rank) {
    final plausibility = searchPlausibility(
      query,
      name: track.name,
      artist: track.artistName,
      album: track.albumName,
      extra: '${track.genre ?? ''} ${track.label ?? ''}',
    );
    final score =
        plausibility +
        exactnessBonus(query, name: track.name, artist: track.artistName) -
        MergedSearch._rankPenalty * rank;
    return _Candidate(
      track: track,
      key: _identity(track),
      plausibility: plausibility,
      score: score,
      order: order,
    );
  }

  final Track track;
  final String key;
  final double plausibility;
  final double score;
  final int order;

  String get isrc => track.isrc?.trim().toUpperCase() ?? '';

  /// This listing, with what only [other] knows filled in: a cover, a
  /// preview, a code.
  _Candidate withDetailsOf(_Candidate other) {
    final extra = other.track;
    final own = track;
    String? missing(String? mine, String? theirs) =>
        (mine == null || mine.trim().isEmpty) &&
            theirs != null &&
            theirs.trim().isNotEmpty
        ? theirs
        : null;
    final merged = own.copyWith(
      coverUrl: missing(own.coverUrl, extra.coverUrl),
      previewUrl: missing(own.previewUrl, extra.previewUrl),
      isrc: missing(own.isrc, extra.isrc),
      releaseDate: missing(own.releaseDate, extra.releaseDate),
      genre: missing(own.genre, extra.genre),
      duration: own.duration <= 0 && extra.duration > 0 ? extra.duration : null,
    );
    return _Candidate(
      track: merged,
      key: key,
      plausibility: plausibility,
      score: score,
      order: order,
    );
  }

  /// What makes two listings one: the same recording, album or artist. A
  /// live take or a remix is another recording, a remaster is not.
  static String _identity(Track track) {
    final artist = firstArtistKey(track.artistName);
    switch (track.itemType) {
      case 'artist':
        return 'artist|${foldForMatch(track.name)}';
      case 'album':
        return 'album|${foldedSongTitle(track.name)}|$artist';
      case 'playlist':
        return 'playlist|${track.source}|${track.id}';
      default:
        final version = _versionNote(track.name);
        return 'track|${foldedSongTitle(track.name)}|$version|$artist';
    }
  }

  static final _notes = RegExp(r'[\(\[]([^\)\]]*)[\)\]]|\s-\s(.*)$');
  static final _versionWords = RegExp(
    r'\b(?:live|remix|mix|acoustic|instrumental|demo|karaoke|cover|session|'
    r'dub|unplugged|reprise)\b',
  );

  /// The notes of a title that make it another recording.
  static String _versionNote(String title) {
    final kept = <String>[];
    for (final match in _notes.allMatches(title)) {
      final note = foldForMatch(match.group(1) ?? match.group(2) ?? '');
      if (_versionWords.hasMatch(note)) kept.add(note);
    }
    return kept.join(' ');
  }
}
