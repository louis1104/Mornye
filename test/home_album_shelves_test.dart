import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/screens/home_tab.dart';

LibraryBrowseEntry album(
  String name, {
  String artist = 'Ann',
  int? year,
  int tracks = 10,
}) => LibraryBrowseEntry(
  source: 'download',
  key: '$artist|$name',
  name: name,
  artist: artist,
  samplePath: '',
  trackCount: tracks,
  year: year,
);

void main() {
  group('the album pad', () {
    test('needs a few albums with a year', () {
      expect(homeAlbumPadPoints([album('A', year: 2000)]), isEmpty);
      expect(
        homeAlbumPadPoints([for (var i = 0; i < 12; i++) album('$i')]),
        isEmpty,
      );
    });

    test('puts old and short albums low left, new and long ones top right', () {
      final albums = [
        for (var i = 0; i < 10; i++)
          album('A$i', year: 1990 + i, tracks: 4 + i),
      ];
      final points = homeAlbumPadPoints(albums);
      expect(points, hasLength(10));
      final oldest = points.firstWhere((p) => p.album.name == 'A0');
      final newest = points.firstWhere((p) => p.album.name == 'A9');
      expect(oldest.x, 0);
      expect(oldest.y, 1);
      expect(newest.x, 1);
      expect(newest.y, 0);
    });

    test('spreads albums by rank when years bunch up', () {
      final albums = [
        for (var i = 0; i < 9; i++) album('A$i', year: 2020, tracks: 10 + i),
        album('Old', year: 1970, tracks: 20),
      ];
      final points = homeAlbumPadPoints(albums);
      final old = points.firstWhere((p) => p.album.name == 'Old');
      expect(old.x, 0);
      final bunched = points.where((p) => p.album.name != 'Old');
      expect(bunched.every((p) => p.x > 0.4 && p.x < 0.8), isTrue);
    });

    test('picks the nearest album', () {
      final albums = [
        for (var i = 0; i < 10; i++)
          album('A$i', year: 1990 + i, tracks: 4 + i),
      ];
      final points = homeAlbumPadPoints(albums);
      expect(homeAlbumPadPick(points, 0, 1)?.name, 'A0');
      expect(homeAlbumPadPick(points, 1, 0)?.name, 'A9');
      expect(homeAlbumPadPick(const [], 0.5, 0.5), isNull);
    });
  });

  group('the album shelves', () {
    test('an album is finished at four fifths of at least three songs', () {
      expect(homeAlbumFinished(played: 8, total: 10), isTrue);
      expect(homeAlbumFinished(played: 7, total: 10), isFalse);
      expect(homeAlbumFinished(played: 2, total: 2), isFalse);
      expect(homeAlbumFinished(played: 3, total: 3), isTrue);
    });

    test('finds the album of a played song by name and artist', () {
      final albums = [
        album('Blue', artist: 'Ann'),
        album('Blue', artist: 'Bob'),
      ];
      expect(homeAlbumMatching(albums, 'blue', 'Bob')?.artist, 'Bob');
      expect(homeAlbumMatching(albums, 'Red', 'Ann'), isNull);
      expect(homeAlbumMatching(albums, 'Blue', '')?.artist, 'Ann');
    });

    test('artists come once each, in an order that holds for the day', () {
      final names = ['Ann', 'Ann ', 'Bob', '', 'Cy'];
      final first = homeArtistsOfTheDay(names, '2026-12-15');
      expect(first, hasLength(3));
      expect(homeArtistsOfTheDay(names.reversed, '2026-12-15'), first);
    });
  });
}
