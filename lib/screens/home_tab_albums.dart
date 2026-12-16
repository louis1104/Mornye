part of 'home_tab.dart';

/// Albums each album shelf of Listen reads.
const _homeAlbumShelfLimit = 16;

/// Favorite artists the shelf of their albums reads from, a new few a day.
const _homeFavoriteArtistsRead = 8;

/// Albums read for the album pad. A larger Library moves the window by name
/// each day, so the pad does not hold the first letters of the alphabet.
const _homeAlbumPadPool = 400;

/// Fewest albums with a year the pad needs to be worth showing.
const _homeAlbumPadMinimum = 8;

/// What a shelf of Library albums reads for: whether scanned files count,
/// and a note of the Library changing, so the shelf reads again.
bool _watchHomeLibrary(Ref ref) {
  final includeLocal = ref.watch(
    settingsProvider.select((s) => s.localLibraryEnabled),
  );
  ref.watch(downloadHistoryProvider.select((s) => s.loadedIndexVersion));
  if (includeLocal) ref.watch(localLibraryIndexRevisionProvider);
  return includeLocal;
}

Future<List<LibraryBrowseEntry>> _homeAlbumsOf(
  QueueLibraryDbQuery query,
) async => [
  for (final row in (await LibraryDatabase.instance.getQueueAlbumPageResult(
    query,
  )).rows)
    LibraryBrowseEntry.fromRow(row, isArtist: false),
];

/// The Library's albums, the most recently added first.
final homeNewAlbumsProvider =
    FutureProvider.autoDispose<List<LibraryBrowseEntry>>((ref) async {
      final includeLocal = _watchHomeLibrary(ref);
      return _homeAlbumsOf(
        QueueLibraryDbQuery(
          includeLocal: includeLocal,
          limit: _homeAlbumShelfLimit,
        ),
      );
    });

/// Library albums of the favorite artists. A new few of the artists show
/// each day, and the albums of one artist stay together.
final homeFavoriteArtistAlbumsProvider =
    FutureProvider.autoDispose<List<LibraryBrowseEntry>>((ref) async {
      final includeLocal = _watchHomeLibrary(ref);
      final names = ref.watch(
        libraryCollectionsProvider.select(
          (s) => s.favoriteArtists.map((entry) => entry.name).join('\n'),
        ),
      );
      final day = listeningDay(DateTime.now());
      final artists = homeArtistsOfTheDay(names.split('\n'), day);
      final albums = <LibraryBrowseEntry>[];
      final seen = <String>{};
      for (final artist in artists.take(_homeFavoriteArtistsRead)) {
        final found = await _homeAlbumsOf(
          QueueLibraryDbQuery(
            includeLocal: includeLocal,
            creditedArtist: artist,
            limit: 4,
          ),
        );
        for (final album in found) {
          if (seen.add('${album.source}|${album.key}')) albums.add(album);
        }
      }
      return albums.take(_homeAlbumShelfLimit).toList();
    });

/// The artist names of [names] that have one, each once, in the day's order.
@visibleForTesting
List<String> homeArtistsOfTheDay(Iterable<String> names, String day) {
  final unique = <String, String>{};
  for (final name in names) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) continue;
    unique.putIfAbsent(trimmed.toLowerCase(), () => trimmed);
  }
  final order = {
    for (final name in unique.values) name: stableTextHash('$day|$name'),
  };
  return order.keys.toList()..sort((a, b) {
    final byOrder = order[a]!.compareTo(order[b]!);
    return byOrder != 0 ? byOrder : a.compareTo(b);
  });
}

/// The Library album called [name] by [artist], or null.
Future<LibraryBrowseEntry?> _homeAlbumNamed(
  String name,
  String artist, {
  required bool includeLocal,
}) async {
  final found = await _homeAlbumsOf(
    QueueLibraryDbQuery(
      includeLocal: includeLocal,
      searchQuery: name,
      limit: 12,
    ),
  );
  return homeAlbumMatching(found, name, artist);
}

/// The album of [albums] called [name], by [artist] when the album has one.
@visibleForTesting
LibraryBrowseEntry? homeAlbumMatching(
  List<LibraryBrowseEntry> albums,
  String name,
  String artist,
) {
  final wanted = name.trim().toLowerCase();
  final by = artist.trim().toLowerCase();
  for (final album in albums) {
    if (album.name.trim().toLowerCase() != wanted) continue;
    final credited = album.artist.trim().toLowerCase();
    if (by.isEmpty ||
        credited.isEmpty ||
        credited.contains(by) ||
        by.contains(credited)) {
      return album;
    }
  }
  return null;
}

/// Whether [played] songs of an album of [total] songs are the whole album
/// for the shelf: at least three songs, and four in five of them.
@visibleForTesting
bool homeAlbumFinished({required int played, required int total}) =>
    total >= 3 && played * 5 >= total * 4;

/// Library albums played through in the last eight weeks, the most
/// recently played first.
final homeFinishedAlbumsProvider =
    FutureProvider.autoDispose<List<LibraryBrowseEntry>>((ref) async {
      if (!ref.watch(
        settingsProvider.select((s) => s.listeningStatisticsEnabled),
      )) {
        return const [];
      }
      final includeLocal = _watchHomeLibrary(ref);
      await listeningRecorder.flush();
      final now = DateTime.now();
      final start = DateTime(now.year, now.month, now.day - 55);
      final end = DateTime(now.year, now.month, now.day + 1);
      final totals = await ListeningStatisticsStore.instance
          .loadReplayableTracks(start, end, limit: 240, latestFirst: true);
      final heard = <String, ListeningTrack>{};
      for (final total in totals) {
        final track = total.track;
        if (track.album.trim().isEmpty) continue;
        heard.putIfAbsent(
          '${track.artist}\u0000${track.album}'.toLowerCase(),
          () => track,
        );
      }
      final finished = <LibraryBrowseEntry>[];
      for (final track in heard.values.take(30)) {
        if (finished.length >= _homeAlbumShelfLimit) break;
        final album = await _homeAlbumNamed(
          track.album,
          track.artist,
          includeLocal: includeLocal,
        );
        if (album == null || album.trackCount < 3) continue;
        final played = (await ListeningStatisticsStore.instance.loadAlbumPlays(
          track.album,
        )).length;
        if (homeAlbumFinished(played: played, total: album.trackCount)) {
          finished.add(album);
        }
      }
      return finished;
    });

/// An album on the pad, at its place: [x] from the oldest year to the
/// newest, [y] from the longest album at the top to the shortest.
typedef HomeAlbumPadPoint = ({LibraryBrowseEntry album, double x, double y});

/// Albums of the pool for the album pad: those with a year, set by where
/// their year and their length rank among the others, so the pad's corners
/// hold the extremes and its middle the typical albums, however the years
/// of the Library bunch up.
@visibleForTesting
List<HomeAlbumPadPoint> homeAlbumPadPoints(List<LibraryBrowseEntry> pool) {
  final albums = [
    for (final album in pool)
      if (album.year != null && album.trackCount > 0) album,
  ];
  if (albums.length < _homeAlbumPadMinimum) return const [];
  Map<LibraryBrowseEntry, double> ranks(num Function(LibraryBrowseEntry) of) {
    final sorted = [...albums]
      ..sort((a, b) {
        final byValue = of(a).compareTo(of(b));
        return byValue != 0 ? byValue : a.key.compareTo(b.key);
      });
    // Albums of the same value share the middle of their run.
    final result = <LibraryBrowseEntry, double>{};
    var start = 0;
    while (start < sorted.length) {
      var end = start;
      while (end + 1 < sorted.length &&
          of(sorted[end + 1]) == of(sorted[start])) {
        end++;
      }
      final place = (start + end) / 2 / (sorted.length - 1);
      for (var i = start; i <= end; i++) {
        result[sorted[i]] = place;
      }
      start = end + 1;
    }
    return result;
  }

  final byYear = ranks((album) => album.year!);
  final byLength = ranks((album) => album.trackCount);
  return [
    for (final album in albums)
      (album: album, x: byYear[album]!, y: 1 - byLength[album]!),
  ];
}

/// The album nearest to ([x], [y]) on the pad, or null for an empty pad.
@visibleForTesting
LibraryBrowseEntry? homeAlbumPadPick(
  List<HomeAlbumPadPoint> points,
  double x,
  double y,
) {
  LibraryBrowseEntry? nearest;
  var best = double.infinity;
  for (final point in points) {
    final dx = point.x - x, dy = point.y - y;
    final distance = dx * dx + dy * dy;
    if (distance < best) {
      best = distance;
      nearest = point.album;
    }
  }
  return nearest;
}

/// The albums of the Library, as the pad places them.
final homeAlbumPadProvider =
    FutureProvider.autoDispose<List<HomeAlbumPadPoint>>((ref) async {
      final includeLocal = _watchHomeLibrary(ref);
      final counts = await ref.watch(
        libraryCountsProvider(
          LibraryCountsRequest.all(localLibraryEnabled: includeLocal),
        ).future,
      );
      final pool = await _homeAlbumsOf(
        QueueLibraryDbQuery(
          includeLocal: includeLocal,
          sortMode: 'a-z',
          limit: _homeAlbumPadPool,
          offset: homeLibraryAlbumPoolOffset(
            counts.albumCount,
            listeningDay(DateTime.now()),
            pool: _homeAlbumPadPool,
          ),
        ),
      );
      return homeAlbumPadPoints(pool);
    });

/// A pad that picks an album of the Library from where it is touched:
/// older to newer along the bottom, short to long up the side. The album
/// nearest to the marker shows under the pad, and opens when it is tapped.
class _HomeAlbumPad extends StatefulWidget {
  const _HomeAlbumPad({required this.points});

  final List<HomeAlbumPadPoint> points;

  @override
  State<_HomeAlbumPad> createState() => _HomeAlbumPadState();
}

class _HomeAlbumPadState extends State<_HomeAlbumPad> {
  static const _padHeight = 168.0;

  /// The marker, from 0 to 1 across and down the pad.
  late Offset _at = _dayStart();

  Offset _dayStart() {
    final day = listeningDay(DateTime.now());
    return Offset(
      0.15 + stableTextHash('$day|x') % 71 / 100,
      0.15 + stableTextHash('$day|y') % 71 / 100,
    );
  }

  void _moveTo(Offset local, Size size) => setState(
    () => _at = Offset(
      (local.dx / size.width).clamp(0.0, 1.0),
      (local.dy / size.height).clamp(0.0, 1.0),
    ),
  );

  void _anywhere() {
    final random = math.Random();
    setState(() => _at = Offset(random.nextDouble(), random.nextDouble()));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final label = Theme.of(
      context,
    ).textTheme.labelSmall?.copyWith(color: colorScheme.onSurfaceVariant);
    final picked = homeAlbumPadPick(widget.points, _at.dx, _at.dy);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: _padHeight,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = Size(constraints.maxWidth, _padHeight);
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanDown: (d) => _moveTo(d.localPosition, size),
                onPanUpdate: (d) => _moveTo(d.localPosition, size),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    color: colorScheme.surfaceContainerHigh,
                    gradient: LinearGradient(
                      begin: Alignment.bottomLeft,
                      end: Alignment.topRight,
                      colors: [
                        colorScheme.surfaceContainerHigh,
                        colorScheme.primaryContainer.withValues(alpha: 0.6),
                      ],
                    ),
                  ),
                  child: Stack(
                    children: [
                      Positioned(
                        top: 8,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: Text(l10n.homeAlbumPadLong, style: label),
                        ),
                      ),
                      Positioned(
                        bottom: 8,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: Text(l10n.homeAlbumPadShort, style: label),
                        ),
                      ),
                      Positioned(
                        left: 12,
                        top: 0,
                        bottom: 0,
                        child: Center(
                          child: Text(l10n.homeAlbumPadOlder, style: label),
                        ),
                      ),
                      Positioned(
                        right: 12,
                        top: 0,
                        bottom: 0,
                        child: Center(
                          child: Text(l10n.homeAlbumPadNewer, style: label),
                        ),
                      ),
                      Positioned(
                        left: _at.dx * size.width - 11,
                        top: _at.dy * size.height - 11,
                        child: IgnorePointer(
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: colorScheme.primary,
                              border: Border.all(
                                color: colorScheme.onPrimary,
                                width: 3,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        if (picked != null)
          _HomeAlbumPadPick(album: picked, onRandom: _anywhere),
      ],
    );
  }
}

/// The album the pad picked: its cover, name, artist, year and length.
class _HomeAlbumPadPick extends StatelessWidget {
  const _HomeAlbumPadPick({required this.album, required this.onRandom});

  final LibraryBrowseEntry album;
  final VoidCallback onRandom;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context).textTheme;
    final details = [
      if (album.year != null) '${album.year}',
      l10n.homeAlbumPadTracks(album.trackCount),
    ].join(' · ');
    return Row(
      children: [
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _openHomeLibraryAlbum(context, album),
            child: Semantics(
              button: true,
              label: l10n.a11yOpenAlbum(album.name),
              child: Row(
                children: [
                  SizedBox.square(
                    dimension: 64,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: _LibraryAlbumArt(
                        album: album,
                        builder: (context, artUri) => PlayerArtwork(
                          artUri: artUri,
                          colorScheme: colorScheme,
                          cacheWidth: 192,
                          iconSize: 28,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          album.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.titleSmall,
                        ),
                        Text(
                          album.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          details,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: l10n.homeAlbumPadRandom,
          icon: const AppIcon(Icons.casino_outlined),
          onPressed: onRandom,
        ),
      ],
    );
  }
}
