import 'package:mornye/utils/name_fold.dart';

// Rules that tell whether two listings describe one song, and how well a
// listing answers a typed search. Services spell titles and credits
// differently, so every comparison folds accents, case and punctuation.

final _artistSeparators = RegExp(
  r'[,;&/+]|\s(?:feat\.?|ft\.?|featuring|with|vs\.?|x)\s',
  caseSensitive: false,
);

/// The credited artists of [artists], one folded name each, in order.
List<String> artistKeys(String artists) => [
  for (final part in artists.split(_artistSeparators))
    if (foldForMatch(part).isNotEmpty) foldForMatch(part),
];

/// The first credited artist of [artists], folded.
String firstArtistKey(String artists) {
  final keys = artistKeys(artists);
  return keys.isEmpty ? '' : keys.first;
}

/// Whether two credit lines name a common artist. A solo credit matches the
/// same name inside a duet's.
bool artistsOverlap(String first, String second) {
  final a = artistKeys(first);
  final b = artistKeys(second);
  if (a.isEmpty || b.isEmpty) return false;
  return a.any(b.contains);
}

/// Whether two listings are one recording: by ISRC when both carry one,
/// otherwise by the same title (notes such as "Remastered" aside) and a
/// common artist.
bool isSameSong({
  required String title,
  required String artist,
  String? isrc,
  required String otherTitle,
  required String otherArtist,
  String? otherIsrc,
}) {
  final codeA = isrc?.trim().toUpperCase() ?? '';
  final codeB = otherIsrc?.trim().toUpperCase() ?? '';
  if (codeA.isNotEmpty && codeB.isNotEmpty) return codeA == codeB;
  final wanted = foldedSongTitle(title);
  if (wanted.isEmpty || wanted != foldedSongTitle(otherTitle)) return false;
  return artistsOverlap(artist, otherArtist);
}

/// Whether [a] and [b] are within one edit (insert, delete, replace or swap
/// two neighbours) of each other: a typed word with a slip in it.
bool withinOneEdit(String a, String b) {
  if (a == b) return true;
  final lengthGap = a.length - b.length;
  if (lengthGap.abs() > 1) return false;
  var start = 0;
  while (start < a.length && start < b.length && a[start] == b[start]) {
    start++;
  }
  if (lengthGap == 0) {
    // One replaced letter, or two neighbours swapped.
    final replaced = a.substring(start + 1) == b.substring(start + 1);
    if (replaced) return true;
    return start + 1 < a.length &&
        a[start] == b[start + 1] &&
        a[start + 1] == b[start] &&
        a.substring(start + 2) == b.substring(start + 2);
  }
  final longer = lengthGap > 0 ? a : b;
  final shorter = lengthGap > 0 ? b : a;
  return longer.substring(start + 1) == shorter.substring(start);
}

/// How well a listing answers [query], from 0 to 1: the share of the typed
/// words found in its title, artist or album. The last word may be unfinished
/// (searches run while typing), and a word with one slip still counts.
double searchPlausibility(
  String query, {
  required String name,
  String artist = '',
  String album = '',
  String extra = '',
}) {
  final words = foldForMatch(
    query,
  ).split(' ').where((word) => word.isNotEmpty).toList();
  if (words.isEmpty) return 1;
  final haystack = foldForMatch('$name $artist $album $extra')
      .split(' ')
      .where((w) => w.isNotEmpty)
      .toSet();
  var found = 0;
  for (var i = 0; i < words.length; i++) {
    final word = words[i];
    final isLast = i == words.length - 1;
    final hit = haystack.any((candidate) {
      if (candidate == word) return true;
      if (isLast && word.length >= 2 && candidate.startsWith(word)) return true;
      return word.length >= 5 && withinOneEdit(candidate, word);
    });
    if (hit) found++;
  }
  return found / words.length;
}

/// A bonus for a listing that is what was typed: its title, or its artist
/// and title together, are the query.
double exactnessBonus(
  String query, {
  required String name,
  String artist = '',
}) {
  final wanted = foldForMatch(query);
  if (wanted.isEmpty) return 0;
  final title = foldedSongTitle(name);
  final plainTitle = foldForMatch(name);
  final credited = foldForMatch('$artist $name');
  final creditedBack = foldForMatch('$name $artist');
  if (wanted == plainTitle || wanted == title) return 0.4;
  if (wanted == credited || wanted == creditedBack) return 0.4;
  if (plainTitle.startsWith(wanted) || credited.startsWith(wanted)) {
    return 0.15;
  }
  return 0;
}
