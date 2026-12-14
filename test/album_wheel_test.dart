import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/album_wheel_provider.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/providers/extension_feeds_provider.dart';
import 'package:mornye/screens/album_wheel_screen.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/genre_taxonomy.dart';

ExploreItem _album(String id, String name, {String? provider}) => ExploreItem(
  id: id,
  uri: 'album:$id',
  type: 'album',
  name: name,
  artists: 'Artist $id',
  providerId: provider,
);

ExtensionFeedShelf _shelf(String title, List<ExploreItem> items) =>
    ExtensionFeedShelf(
      'hub',
      ExploreSection(uri: 'shelf:$title', title: title, items: items),
    );

List<String> _names(List<GenreNode> nodes) => [
  for (final node in nodes) node.name,
];

void main() {
  group('the genre of a shelf', () {
    test('comes from its title, family first', () {
      expect(_names(shelfGenrePath('Last.fm: Top Trance albums')), [
        'Electronic',
        'Trance',
      ]);
      final shoegaze = shelfGenrePath('Last.fm: Discover Shoegaze');
      expect(shoegaze.first.name, 'Rock');
      expect(shoegaze.last.name, 'Shoegaze');
    });

    test('is none for a title that names no genre', () {
      expect(shelfGenrePath('Because you play Burial'), isEmpty);
      expect(shelfGenrePath(''), isEmpty);
    });
  });

  group('the albums of the feeds', () {
    final pool = albumWheelPoolOf([
      _shelf('Last.fm: Top Trance albums', [
        _album('a1', 'First'),
        const ExploreItem(
          id: 's1',
          uri: 'track:s1',
          type: 'track',
          name: 'A song',
          artists: 'Someone',
          albumId: 'a2',
          albumName: 'Second',
        ),
        const ExploreItem(
          id: 'p1',
          uri: 'playlist:p1',
          type: 'playlist',
          name: 'A playlist',
          artists: '',
        ),
      ]),
      _shelf('Editorial picks', [
        _album('a1', 'First'),
        _album('a3', 'Third', provider: 'other'),
      ]),
    ]);

    test('count an album, and the album of a song, once', () {
      expect(pool.albums.map((album) => album.name), [
        'First',
        'Second',
        'Third',
      ]);
      expect(pool.albums.last.extensionId, 'other');
      expect(pool.albums.first.extensionId, 'hub');
    });

    test('keep the genres of the shelf they came from', () {
      expect(pool.albumsOf('trance').map((album) => album.name), [
        'First',
        'Second',
      ]);
      expect(pool.albumsOf('electronic'), hasLength(2));
      expect(pool.albumsOf(null), hasLength(3));
      expect(pool.genres.map((genre) => genre.name), ['Electronic', 'Trance']);
      expect(pool.genres.first.count, 2);
      expect(pool.genres.first.depth, 0);
    });
  });

  group('the wheel', () {
    final pool = albumWheelPoolOf([
      _shelf('Last.fm: Top Trance albums', [
        _album('a1', 'First'),
        _album('a2', 'Second'),
      ]),
      _shelf('Editorial picks', [_album('a3', 'Third')]),
    ]);

    Future<void> open(WidgetTester tester, AlbumWheelPool pool) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [albumWheelPoolProvider.overrideWith((ref) => pool)],
          child: MaterialApp(
            theme: AppTheme.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const AlbumWheelScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
    }

    testWidgets('asks for a genre before it turns', (tester) async {
      await open(tester, pool);
      expect(tester.takeException(), isNull);

      expect(find.text('What are you in the mood for?'), findsOneWidget);
      expect(find.text('Anything · 3'), findsOneWidget);
      expect(find.text('Trance · 2'), findsOneWidget);
      expect(find.text('Open album'), findsNothing);
    });

    testWidgets('then shows only the albums of that genre', (tester) async {
      await open(tester, pool);
      await tester.tap(find.text('Trance · 2'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);

      expect(find.text('Open album'), findsOneWidget);
      expect(find.text('Third'), findsNothing);
      expect(
        find.text('First').evaluate().length +
            find.text('Second').evaluate().length,
        greaterThanOrEqualTo(1),
      );
    });

    testWidgets('says so when the feeds hold no albums', (tester) async {
      await open(tester, const AlbumWheelPool());
      expect(tester.takeException(), isNull);
      expect(find.textContaining('No albums to spin yet'), findsOneWidget);
    });
  });
}
