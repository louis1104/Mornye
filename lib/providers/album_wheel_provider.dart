import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_genres_provider.dart';
import 'package:mornye/providers/library_song_reads.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/providers/extension_feeds_provider.dart';
import 'package:mornye/utils/genre_taxonomy.dart';

/// One album on the wheel.
class WheelAlbum {
  const WheelAlbum({
    required this.id,
    required this.name,
    required this.artist,
    required this.extensionId,
    this.coverUrl,
    this.genreKeys = const {},
    this.library,
  });

  /// The Library album this is, for one that opens as the Library opens it.
  final LibraryBrowseEntry? library;

  final String id;
  final String name;
  final String artist;

  /// The extension the album opens in.
  final String extensionId;
  final String? coverUrl;

  /// The keys of the genres the album's shelf names, with their families.
  final Set<String> genreKeys;
}

/// A genre the wheel can be set to, with how many albums it holds.
class WheelGenre {
  const WheelGenre({
    required this.key,
    required this.name,
    required this.count,
    required this.depth,
  });

  final String key;
  final String name;
  final int count;

  /// 0 for a family such as Rock, deeper for the genres under it.
  final int depth;
}

/// The albums the feeds offer and the genres they cover.
class AlbumWheelPool {
  const AlbumWheelPool({this.albums = const [], this.genres = const []});

  final List<WheelAlbum> albums;

  /// Most albums first, each genre once.
  final List<WheelGenre> genres;

  /// The albums of the genre with [genreKey]; all of them for null.
  List<WheelAlbum> albumsOf(String? genreKey) => genreKey == null
      ? albums
      : [
          for (final album in albums)
            if (album.genreKeys.contains(genreKey)) album,
        ];
}

final _shelfWords = RegExp(
  r'\b(top|best|new|discover|essentials?|picks?|albums?|releases?|mix|radio|'
  r'from|the|this|week|today)\b',
  caseSensitive: false,
);

/// The genre a shelf's title names, family first, so `Last.fm: Top Trance
/// albums` gives Electronic then Trance. Empty for a title that names none,
/// such as `Because you play Burial`.
List<GenreNode> shelfGenrePath(String title, {GenreTaxonomy? taxonomy}) {
  final list = taxonomy ?? GenreTaxonomy.shipped;
  final afterSource = title.contains(':')
      ? title.substring(title.indexOf(':') + 1)
      : title;
  final plain = afterSource
      .replaceAll(_shelfWords, ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  for (final text in [afterSource.trim(), plain]) {
    if (text.isEmpty) continue;
    final node = list.find(text);
    if (node != null) return node.path;
  }
  return const [];
}

/// The albums of [shelves]: an album item is one, and so is the album a
/// song item names. An album that shelves repeat counts once and keeps every
/// genre they name.
AlbumWheelPool albumWheelPoolOf(
  Iterable<ExtensionFeedShelf> shelves, {
  GenreTaxonomy? taxonomy,
}) {
  final byKey = <String, WheelAlbum>{};
  final names = <String, ({String name, int depth})>{};

  for (final shelf in shelves) {
    final path = shelfGenrePath(shelf.section.title, taxonomy: taxonomy);
    final keys = {for (final node in path) node.key};
    for (final node in path) {
      names[node.key] = (name: node.name, depth: node.depth);
    }
    for (final item in shelf.section.items) {
      final owner = (item.providerId ?? '').trim().isNotEmpty
          ? item.providerId!.trim()
          : shelf.extensionId;
      final String id, name;
      switch (item.type) {
        case 'album':
          id = item.id;
          name = item.name;
        case 'playlist' || 'artist':
          continue;
        default:
          id = item.albumId ?? '';
          name = item.albumName ?? '';
      }
      if (name.trim().isEmpty) continue;
      final artist = item.artists.trim();
      final identity = id.isNotEmpty
          ? '$owner|$id'
          : '${name.trim().toLowerCase()}|${artist.toLowerCase()}';
      final known = byKey[identity];
      if (known != null) {
        byKey[identity] = WheelAlbum(
          id: known.id,
          name: known.name,
          artist: known.artist,
          extensionId: known.extensionId,
          coverUrl: known.coverUrl ?? item.coverUrl,
          genreKeys: {...known.genreKeys, ...keys},
        );
        continue;
      }
      byKey[identity] = WheelAlbum(
        id: id,
        name: name.trim(),
        artist: artist,
        extensionId: owner,
        coverUrl: item.coverUrl,
        genreKeys: keys,
      );
    }
  }

  final albums = byKey.values.toList(growable: false);
  final counts = <String, int>{};
  for (final album in albums) {
    for (final key in album.genreKeys) {
      counts.update(key, (n) => n + 1, ifAbsent: () => 1);
    }
  }
  final genres =
      [
        for (final entry in counts.entries)
          if (names[entry.key] case final named?)
            WheelGenre(
              key: entry.key,
              name: named.name,
              count: entry.value,
              depth: named.depth,
            ),
      ]..sort((a, b) {
        final byCount = b.count.compareTo(a.count);
        return byCount != 0 ? byCount : a.name.compareTo(b.name);
      });
  return AlbumWheelPool(albums: albums, genres: genres);
}

/// The albums on the shelves Discover shows now, and their genres.
final albumWheelPoolProvider = Provider<AlbumWheelPool>(
  (ref) => albumWheelPoolOf(ref.watch(homeExtensionFeedsProvider)),
);

/// The genres of the downloaded library, most songs first.
final libraryWheelGenresProvider =
    FutureProvider.autoDispose<List<WheelGenre>>((ref) async {
      final genres = await ref.watch(libraryGenresProvider.future);
      return [
        for (final genre in genres)
          WheelGenre(
            key: genre.key,
            name: genre.name,
            count: genre.trackCount,
            depth: 0,
          ),
      ]..sort((a, b) => b.count.compareTo(a.count));
    });

/// Albums of the downloaded library, of the genre with the key (any for
/// null): up to 300 of them, from the start of the list.
final libraryWheelAlbumsProvider = FutureProvider.autoDispose
    .family<List<WheelAlbum>, String?>((ref, genreKey) async {
      final includeLocal = watchLibrarySongs(ref);
      final tags = genreKey == null
          ? null
          : (await ref.watch(libraryGenreTagsProvider.future))[genreKey];
      final page = await LibraryDatabase.instance.getQueueAlbumPageResult(
        QueueLibraryDbQuery(
          includeLocal: includeLocal,
          sortMode: 'a-z',
          limit: 300,
          genreTags: tags,
        ),
      );
      return [
        for (final row in page.rows)
          if (LibraryBrowseEntry.fromRow(row, isArtist: false)
              case final entry when entry.name.trim().isNotEmpty)
            WheelAlbum(
              id: entry.key,
              name: entry.name,
              artist: entry.artist,
              extensionId: '',
              coverUrl: entry.cover,
              library: entry,
            ),
      ];
    });
