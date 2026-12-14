import 'package:mornye/utils/genre_tags.dart';
import 'package:mornye/utils/genre_taxonomy_data.dart';

/// A spelling-free key: lowercase letters and digits only, with `&` and `+`
/// read as "and", so `Post Punk`, `post-punk` and `POST-PUNK` agree and
/// `R&B` agrees with `R and B`.
String genreSpellingKey(String text) => text
    .toLowerCase()
    .replaceAll('&', 'and')
    .replaceAll('+', 'and')
    .replaceAll(_notLetterOrDigit, '');

final _notLetterOrDigit = RegExp(r'[^\p{L}\p{N}]', unicode: true);

/// One genre of [GenreTaxonomy]: a family, a genre or a subgenre.
class GenreNode {
  GenreNode._(this.name, this.parent) : key = name.trim().toLowerCase();

  /// The name the app shows for the genre.
  final String name;

  /// The key a Library genre of this name has: the name, trimmed and
  /// lowercased, as every genre key is.
  final String key;

  final GenreNode? parent;
  final List<GenreNode> children = [];

  /// How many levels this genre sits under its family: 0 for a family.
  int get depth => parent == null ? 0 : parent!.depth + 1;

  /// The family first, then each genre down to this one.
  List<GenreNode> get path => [...?parent?.path, this];

  /// This genre and every genre under it, in list order.
  Iterable<GenreNode> get subtree sync* {
    yield this;
    for (final child in children) {
      yield* child.subtree;
    }
  }

  @override
  String toString() => name;
}

/// Mornye's genre list: families holding genres holding subgenres, with the
/// other spellings of each name.
///
/// It is written from common usage, in the names a music database uses, so a
/// tag spelled `post punk`, `Post-Punk` or `postpunk` is one genre and sits
/// under its family. See `scripts/genre_taxonomy.txt` to edit it.
class GenreTaxonomy {
  GenreTaxonomy._(this.roots, this._byKey);

  /// The list the app ships.
  static final GenreTaxonomy shipped = GenreTaxonomy.parse(
    genreTaxonomySource,
  );

  /// The families, in list order.
  final List<GenreNode> roots;

  final Map<String, GenreNode> _byKey;

  /// Reads a list written as `scripts/genre_taxonomy.txt` is: one name per
  /// line, two spaces of indent for each level and the other spellings after
  /// the name, split by `|`. A spelling that an earlier name already owns is
  /// left to it.
  factory GenreTaxonomy.parse(String source) {
    final roots = <GenreNode>[];
    final byKey = <String, GenreNode>{};
    final stack = <GenreNode>[];
    for (final line in source.split('\n')) {
      final text = line.trimRight();
      if (text.trim().isEmpty || text.trimLeft().startsWith('#')) continue;
      final depth = (text.length - text.trimLeft().length) ~/ 2;
      final names = [
        for (final part in text.trim().split('|'))
          if (part.trim().isNotEmpty) part.trim(),
      ];
      if (names.isEmpty) continue;
      if (depth > stack.length) continue;
      stack.length = depth;
      final node = GenreNode._(names.first, depth == 0 ? null : stack.last);
      (node.parent?.children ?? roots).add(node);
      stack.add(node);
      for (final spelling in names) {
        byKey.putIfAbsent(genreSpellingKey(spelling), () => node);
      }
    }
    return GenreTaxonomy._(roots, byKey);
  }

  /// The genre a tag [name] spells, null for a name the list does not know.
  GenreNode? find(String name) => _byKey[genreSpellingKey(name)];

  /// The genre with the Library [key], null when the list has none.
  GenreNode? findByKey(String key) {
    final node = _byKey[genreSpellingKey(key)];
    return node != null && node.key == key.trim().toLowerCase() ? node : null;
  }

  /// Every genre of the list, family by family.
  Iterable<GenreNode> get all sync* {
    for (final root in roots) {
      yield* root.subtree;
    }
  }
}

/// What a tag [name] is called in the Library, and the key that groups it: a
/// name the list knows takes its listed name, so every spelling joins one
/// genre. Any other name stays as written, grouped by trimmed lowercase.
({String key, String name, GenreNode? node}) canonicalGenre(
  String name, {
  GenreTaxonomy? taxonomy,
}) {
  final node = (taxonomy ?? GenreTaxonomy.shipped).find(name);
  if (node != null) return (key: node.key, name: node.name, node: node);
  return (key: name.trim().toLowerCase(), name: name.trim(), node: null);
}

/// The Library key of a genre that holds the songs of its whole branch: the
/// genre with the key [genreKey] and every subgenre under it.
String genreBranchKey(String genreKey) => '$_branchPrefix$genreKey';

/// The genre key behind [branchKey], null when it is not a branch key.
String? genreOfBranchKey(String branchKey) => branchKey.startsWith(_branchPrefix)
    ? branchKey.substring(_branchPrefix.length)
    : null;

const _branchPrefix = 'branch:';

/// A genre of a song's tag, with where it sits in the list.
class GenreLabel {
  const GenreLabel({
    required this.key,
    required this.name,
    required this.path,
    required this.songsKey,
  });

  /// The genre's Library key.
  final String key;
  final String name;

  /// The family, then each genre down to this one; just the name for a
  /// genre outside the list.
  final List<String> path;

  /// The key of the Library songs that sit under this genre: its whole
  /// branch when subgenres are listed under it.
  final String songsKey;

  /// [path] as one line, such as `Rock › Alternative Rock › Shoegaze`.
  String get pathLabel => path.join(' › ');
}

/// The genres that [tags] name, most songs first (in tag order when songs
/// tie) and each once: a song tagged `Rock; Shoegaze` and an album of such
/// songs give the same two.
/// [separator] is the user's own genre separator, as [splitGenreTag] reads
/// it.
List<GenreLabel> genreLabelsOfTags(
  Iterable<String?> tags, {
  String separator = '',
  GenreTaxonomy? taxonomy,
}) {
  final counts = <String, int>{};
  final labels = <String, GenreLabel>{};
  for (final tag in tags) {
    final seen = <String>{};
    for (final name in splitGenreTag(tag, separator: separator)) {
      final genre = canonicalGenre(name, taxonomy: taxonomy);
      if (!seen.add(genre.key)) continue;
      counts.update(genre.key, (n) => n + 1, ifAbsent: () => 1);
      final node = genre.node;
      labels.putIfAbsent(
        genre.key,
        () => GenreLabel(
          key: genre.key,
          name: genre.name,
          path: node == null
              ? [genre.name]
              : [for (final above in node.path) above.name],
          songsKey: node != null && node.children.isNotEmpty
              ? genreBranchKey(genre.key)
              : genre.key,
        ),
      );
    }
  }
  // Most songs first; the order of the tags when songs tie.
  final keys = counts.keys.toList();
  final firstSeen = {for (final (i, key) in keys.indexed) key: i};
  keys.sort((a, b) {
    final order = counts[b]!.compareTo(counts[a]!);
    return order != 0 ? order : firstSeen[a]!.compareTo(firstSeen[b]!);
  });
  return [for (final key in keys) labels[key]!];
}
