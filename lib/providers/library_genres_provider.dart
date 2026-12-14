import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_song_reads.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/utils/genre_tags.dart';
import 'package:mornye/utils/genre_taxonomy.dart';

class _Genre {
  final spellings = <String, int>{};
  int trackCount = 0;
  String? cover;
  String? samplePath;
}

/// The genres of [rows] from [LibraryDatabase.getGenreSpellings], by key.
/// A tag that lists several genres ([splitGenreTag], with the user's genre
/// [separator]) counts its songs under each. A genre the list knows
/// ([GenreTaxonomy]) takes its listed name, so `Post Punk` and `post-punk`
/// are one genre; any other genre takes its most common spelling. Every
/// genre takes the cover of the first tag that has one.
List<LibraryBrowseEntry> libraryGenresFromRows(
  Iterable<Map<String, Object?>> rows, {
  String separator = '',
}) {
  final genres = <String, _Genre>{};
  for (final row in rows) {
    final cover = row['cover_path'] as String? ?? row['cover_url'] as String?;
    final samplePath = row['sample_file_path'] as String? ?? '';
    final count = (row['track_count'] as num?)?.toInt() ?? 0;
    final names = splitGenreTag(
      row['genre_name'] as String?,
      separator: separator,
    );
    // Two spellings of one genre in one tag count the song once.
    final seen = <String>{};
    for (final name in names) {
      final canonical = canonicalGenre(name);
      if (!seen.add(canonical.key)) continue;
      final genre = genres.putIfAbsent(canonical.key, _Genre.new);
      genre.spellings.update(
        canonical.name,
        (n) => n + count,
        ifAbsent: () => count,
      );
      genre.trackCount += count;
      if (genre.cover == null && cover != null) {
        genre.cover = cover;
        genre.samplePath = samplePath;
      }
      genre.samplePath ??= samplePath;
    }
  }
  return [
    for (final key in genres.keys.toList()..sort())
      LibraryBrowseEntry(
        source: '',
        key: key,
        name: _mostCommonSpelling(genres[key]!.spellings),
        artist: '',
        cover: genres[key]!.cover,
        samplePath: genres[key]!.samplePath ?? '',
        trackCount: genres[key]!.trackCount,
      ),
  ];
}

/// The spelling with the most songs; the first in order when they tie.
String _mostCommonSpelling(Map<String, int> spellings) =>
    spellings.entries.reduce((best, next) {
      final order = next.value.compareTo(best.value);
      return order > 0 || (order == 0 && next.key.compareTo(best.key) < 0)
          ? next
          : best;
    }).key;

/// For each genre key of [libraryGenresFromRows], the genre tags of [rows]
/// that list it, as the database compares them.
Map<String, List<String>> libraryGenreTagsFromRows(
  Iterable<Map<String, Object?>> rows, {
  String separator = '',
}) {
  final tags = <String, Set<String>>{};
  for (final row in rows) {
    final tag = row['genre_key'] as String? ?? '';
    if (tag.isEmpty) continue;
    final names = splitGenreTag(
      row['genre_name'] as String?,
      separator: separator,
    );
    for (final name in names) {
      tags.putIfAbsent(canonicalGenre(name).key, () => {}).add(tag);
    }
  }
  return {for (final entry in tags.entries) entry.key: entry.value.toList()};
}

/// A genre of the Genres tree: a family, a genre or a subgenre of the list
/// that the Library has songs in, or one of its songs' genres outside the
/// list.
class LibraryGenreBranch {
  const LibraryGenreBranch({
    required this.key,
    required this.name,
    required this.ownCount,
    required this.branchCount,
    this.children = const [],
  });

  /// The genre's Library key, as [libraryGenresFromRows] gives it.
  final String key;
  final String name;

  /// Songs tagged this genre itself.
  final int ownCount;

  /// Songs tagged this genre or any genre under it, each counted once.
  final int branchCount;

  /// The genres under this one that the Library has songs in.
  final List<LibraryGenreBranch> children;

  /// The key that reads the songs of the whole branch: the genre's own key
  /// when nothing is under it.
  String get songsKey => children.isEmpty ? key : genreBranchKey(key);
}

/// The Library's genres as a tree, and the tags that list each branch.
class LibraryGenreTree {
  const LibraryGenreTree({this.roots = const [], this.tagsByBranch = const {}});

  /// The families the Library has songs in, then its genres outside the list.
  final List<LibraryGenreBranch> roots;

  /// For each [genreBranchKey], the genre tags of the whole branch.
  final Map<String, List<String>> tagsByBranch;
}

/// The Genres tree of [rows], as [libraryGenresFromRows] reads them. A song
/// counts once in every branch above its genres, even when its tag lists
/// two genres of the same branch. Families and their genres are ordered by
/// songs, then by name.
LibraryGenreTree libraryGenreTreeFromRows(
  Iterable<Map<String, Object?>> rows, {
  String separator = '',
  GenreTaxonomy? taxonomy,
}) {
  final list = rows.toList(growable: false);
  final own = <String, Set<int>>{};
  final branch = <String, Set<int>>{};
  final outside = <String, Map<String, int>>{};
  final nearest = <String, GenreNode>{};
  for (var i = 0; i < list.length; i++) {
    final count = (list[i]['track_count'] as num?)?.toInt() ?? 0;
    final names = splitGenreTag(
      list[i]['genre_name'] as String?,
      separator: separator,
    );
    for (final name in names) {
      final genre = canonicalGenre(name, taxonomy: taxonomy);
      own.putIfAbsent(genre.key, () => {}).add(i);
      if (genre.node case final node?) {
        for (final above in node.path) {
          branch.putIfAbsent(above.key, () => {}).add(i);
        }
      } else {
        outside
            .putIfAbsent(genre.key, () => {})
            .update(genre.name, (n) => n + count, ifAbsent: () => count);
        // A genre outside the list sits under the listed genre it is
        // nearest to, so its songs are counted there too.
        if (genre.near case final near?) {
          nearest[genre.key] = near;
          for (final above in near.path) {
            branch.putIfAbsent(above.key, () => {}).add(i);
          }
        }
      }
    }
  }
  int songs(Iterable<int> indexes) => indexes.fold(
    0,
    (sum, i) => sum + ((list[i]['track_count'] as num?)?.toInt() ?? 0),
  );
  List<String> tagsOf(Iterable<int> indexes) => {
    for (final i in indexes)
      if ((list[i]['genre_key'] as String? ?? '').isNotEmpty)
        list[i]['genre_key'] as String,
  }.toList();
  int bySongs(LibraryGenreBranch a, LibraryGenreBranch b) {
    final order = b.branchCount.compareTo(a.branchCount);
    return order != 0 ? order : a.name.compareTo(b.name);
  }

  LibraryGenreBranch outsideBranch(String key) => LibraryGenreBranch(
    key: key,
    name: _mostCommonSpelling(outside[key]!),
    ownCount: songs(own[key]!),
    branchCount: songs(own[key]!),
  );
  final under = <String, List<LibraryGenreBranch>>{};
  for (final entry in nearest.entries) {
    under
        .putIfAbsent(entry.value.key, () => [])
        .add(outsideBranch(entry.key));
  }

  final tagsByBranch = <String, List<String>>{};
  LibraryGenreBranch? build(GenreNode node) {
    final within = branch[node.key];
    if (within == null) return null;
    tagsByBranch[genreBranchKey(node.key)] = tagsOf(within);
    return LibraryGenreBranch(
      key: node.key,
      name: node.name,
      ownCount: songs(own[node.key] ?? const <int>{}),
      branchCount: songs(within),
      children: [
        for (final child in node.children) ?build(child),
        ...?under[node.key],
      ]..sort(bySongs),
    );
  }

  final tax = taxonomy ?? GenreTaxonomy.shipped;
  return LibraryGenreTree(
    roots: [
      for (final root in tax.roots) ?build(root),
      for (final key in outside.keys)
        if (!nearest.containsKey(key)) outsideBranch(key),
    ]..sort(bySongs),
    tagsByBranch: tagsByBranch,
  );
}

/// A plain-text list of the tags the Library has, the most used first, and
/// where each one sits in the genre list, to paste when the list needs
/// work: `songs, tab, tag as written, tab, where it sits`.
String libraryGenreReportFromRows(
  Iterable<Map<String, Object?>> rows, {
  String separator = '',
  GenreTaxonomy? taxonomy,
  int limit = 600,
}) {
  final counts = <String, int>{};
  final spelled = <String, String>{};
  for (final row in rows) {
    final count = (row['track_count'] as num?)?.toInt() ?? 0;
    final names = splitGenreTag(
      row['genre_name'] as String?,
      separator: separator,
    );
    for (final name in names) {
      final key = name.toLowerCase();
      spelled.putIfAbsent(key, () => name);
      counts.update(key, (n) => n + count, ifAbsent: () => count);
    }
  }
  final keys = counts.keys.toList()
    ..sort((a, b) {
      final order = counts[b]!.compareTo(counts[a]!);
      return order != 0 ? order : a.compareTo(b);
    });
  String path(GenreNode node) => node.path.map((n) => n.name).join(' > ');
  final lines = <String>[
    'Mornye genre report: ${keys.length} tags',
    'songs\ttag\twhere it sits',
  ];
  for (final key in keys.take(limit)) {
    final genre = canonicalGenre(spelled[key]!, taxonomy: taxonomy);
    final where = genre.node != null
        ? path(genre.node!)
        : genre.near != null
        ? 'NOT IN THE LIST, nearest: ${path(genre.near!)}'
        : 'NOT IN THE LIST';
    lines.add('${counts[key]}\t${spelled[key]}\t$where');
  }
  return lines.join('\n');
}

/// Each spelling of each genre tag, from one grouped query. Rebuilt when
/// the Library's songs change.
final _libraryGenreRowsProvider =
    FutureProvider.autoDispose<List<Map<String, Object?>>>((ref) {
      final includeLocal = watchLibrarySongs(ref);
      return LibraryDatabase.instance.getGenreSpellings(
        includeLocal: includeLocal,
      );
    });

String _watchSeparator(Ref ref) =>
    ref.watch(settingsProvider.select((s) => s.metadataSeparators.genre));

/// The Library's genres by name.
final libraryGenresProvider =
    FutureProvider.autoDispose<List<LibraryBrowseEntry>>((ref) async {
      final separator = _watchSeparator(ref);
      return libraryGenresFromRows(
        await ref.watch(_libraryGenreRowsProvider.future),
        separator: separator,
      );
    });

/// For each genre key, the song genre tags that list it.
final libraryGenreTagsProvider =
    FutureProvider.autoDispose<Map<String, List<String>>>((ref) async {
      final separator = _watchSeparator(ref);
      return libraryGenreTagsFromRows(
        await ref.watch(_libraryGenreRowsProvider.future),
        separator: separator,
      );
    });

/// The Library's genres as a tree under their families.
final libraryGenreTreeProvider = FutureProvider.autoDispose<LibraryGenreTree>((
  ref,
) async {
  final separator = _watchSeparator(ref);
  return libraryGenreTreeFromRows(
    await ref.watch(_libraryGenreRowsProvider.future),
    separator: separator,
  );
});

/// The songs of the genre with the given key, by title, read in bounded
/// pages of the Songs list's query. A [genreBranchKey] reads the songs of
/// the genre and of every subgenre under it.
final libraryGenreSongsProvider = FutureProvider.autoDispose
    .family<List<UnifiedLibraryItem>, String>((ref, genre) async {
      final includeLocal = watchLibrarySongs(ref);
      final separator = _watchSeparator(ref);
      final rows = await ref.watch(_libraryGenreRowsProvider.future);
      final tags = genreOfBranchKey(genre) == null
          ? libraryGenreTagsFromRows(rows, separator: separator)[genre]
          : libraryGenreTreeFromRows(
              rows,
              separator: separator,
            ).tagsByBranch[genre];
      if (tags == null) return const [];
      return readLibrarySongs(includeLocal: includeLocal, genreTags: tags);
    });

/// The genre report of the Library's tags ([libraryGenreReportFromRows]).
final libraryGenreReportProvider = FutureProvider.autoDispose<String>((
  ref,
) async {
  final separator = _watchSeparator(ref);
  return libraryGenreReportFromRows(
    await ref.watch(_libraryGenreRowsProvider.future),
    separator: separator,
  );
});
