import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/controllers/home_search_logic.dart';
import 'package:mornye/models/extension.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/services/merged_search.dart';

Track _song(
  String id,
  String name,
  String artist, {
  String source = 'a',
  String? isrc,
  String? cover,
  String? preview,
  String? type,
  String album = '',
}) => Track(
  id: id,
  name: name,
  artistName: artist,
  albumName: album,
  duration: 200,
  source: source,
  isrc: isrc,
  coverUrl: cover,
  previewUrl: preview,
  itemType: type,
);

Extension _source(
  String id, {
  bool enabled = true,
  bool primary = false,
  String? icon,
  bool search = true,
}) => Extension(
  id: id,
  name: id,
  displayName: id,
  version: '1',
  description: 'test',
  enabled: enabled,
  status: 'loaded',
  searchBehavior: search
      ? SearchBehavior(enabled: true, primary: primary, icon: icon)
      : null,
);

void main() {
  group('MergedSearch', () {
    test('listings that do not answer the search are dropped', () {
      final merged = MergedSearch.merge('karma police', [
        (
          sourceId: 'a',
          tracks: [
            _song('1', 'Karma Police', 'Radiohead'),
            _song('2', 'Halo', 'Beyoncé'),
            _song('3', 'Karma Chameleon', 'Culture Club'),
          ],
        ),
      ]);
      expect(merged.map((t) => t.id), ['1']);
    });

    test('the same song from two sources is shown once, with its details', () {
      final merged = MergedSearch.merge('creep radiohead', [
        (
          sourceId: 'a',
          tracks: [_song('1', 'Creep', 'Radiohead', source: 'a')],
        ),
        (
          sourceId: 'b',
          tracks: [
            _song(
              '9',
              'Creep (Remastered)',
              'Radiohead',
              source: 'b',
              cover: 'https://x.test/cover.jpg',
              preview: 'https://x.test/preview.mp3',
              isrc: 'GBAYE9200070',
            ),
          ],
        ),
      ]);
      expect(merged, hasLength(1));
      expect(merged.single.source, 'a');
      expect(merged.single.coverUrl, 'https://x.test/cover.jpg');
      expect(merged.single.previewUrl, 'https://x.test/preview.mp3');
      expect(merged.single.isrc, 'GBAYE9200070');
    });

    test('a live take or a remix is not the studio song', () {
      final merged = MergedSearch.merge('creep radiohead', [
        (
          sourceId: 'a',
          tracks: [
            _song('1', 'Creep', 'Radiohead'),
            _song('2', 'Creep (Live)', 'Radiohead'),
            _song('3', 'Creep (Some Remix)', 'Radiohead'),
          ],
        ),
      ]);
      expect(merged, hasLength(3));
    });

    test('one recording code joins listings with different titles', () {
      final merged = MergedSearch.merge('rain song led zeppelin', [
        (
          sourceId: 'a',
          tracks: [
            _song('1', 'The Rain Song', 'Led Zeppelin', isrc: 'GBAHT7300007'),
          ],
        ),
        (
          sourceId: 'b',
          tracks: [
            _song(
              '2',
              'Rain Song',
              'Led Zeppelin',
              source: 'b',
              isrc: 'GBAHT7300007',
            ),
          ],
        ),
      ]);
      expect(merged, hasLength(1));
    });

    test('no source floods the top of the list', () {
      List<Track> many(String source) => [
        for (var i = 0; i < 6; i++)
          _song('$source$i', 'Blue $source$i', 'Band', source: source),
      ];
      final merged = MergedSearch.merge('blue band', [
        (sourceId: 'a', tracks: many('a')),
        (sourceId: 'b', tracks: many('b')),
      ]);
      final firstFour = merged.take(4).map((t) => t.source).toSet();
      expect(firstFour, {'a', 'b'});
    });

    test('an exact title is ranked above a partial one', () {
      final merged = MergedSearch.merge('halo', [
        (
          sourceId: 'a',
          tracks: [
            _song('1', 'Halo Effect', 'Someone'),
            _song('2', 'Halo', 'Beyoncé'),
          ],
        ),
      ]);
      expect(merged.first.id, '2');
    });

    test('when nothing is plausible the best guesses are still shown', () {
      final merged = MergedSearch.merge('zzzz qqqq', [
        (sourceId: 'a', tracks: [_song('1', 'Something', 'Else')]),
      ]);
      expect(merged.map((t) => t.id), ['1']);
    });

    test('albums, artists and playlists are not mixed up', () {
      final merged = MergedSearch.merge('blur', [
        (
          sourceId: 'a',
          tracks: [
            _song('1', 'Blur', 'Blur', type: 'artist'),
            _song('2', 'Blur', 'Blur', type: 'album'),
            _song('3', 'Blur', 'Blur'),
          ],
        ),
        (
          sourceId: 'b',
          tracks: [_song('4', 'Blur', 'Blur', source: 'b', type: 'artist')],
        ),
      ]);
      final kinds = [for (final t in merged) t.itemType ?? 'track']..sort();
      expect(kinds, ['album', 'artist', 'track']);
    });

    test('an empty search result is empty', () {
      expect(MergedSearch.merge('x', const []), isEmpty);
    });
  });

  group('search sources', () {
    test('only music searches are merged, the primary one first', () {
      final sources = mergeableSearchExtensions([
        _source('plain'),
        _source('video', icon: 'video'),
        _source('off', enabled: false),
        _source('main', primary: true),
        _source('nosearch', search: false),
      ]);
      expect(sources.map((e) => e.id), ['main', 'plain']);
    });

    test('several sources search together unless one was chosen', () {
      final extensions = [_source('a'), _source('b')];
      expect(searchesAllSources(null, extensions), isTrue);
      expect(searchesAllSources('', extensions), isTrue);
      expect(searchesAllSources(allSourcesSearchId, extensions), isTrue);
      expect(searchesAllSources('a', extensions), isFalse);
      expect(searchesAllSources('gone', extensions), isTrue);
      expect(searchesAllSources(null, [_source('a')]), isFalse);
      expect(searchesAllSources(allSourcesSearchId, [_source('a')]), isFalse);
    });

    test('the search target is the sentinel only when merging', () {
      final extensions = [_source('a'), _source('b', primary: true)];
      expect(
        HomeSearchProviderPolicy.resolveSearchTarget(null, extensions),
        allSourcesSearchId,
      );
      expect(
        HomeSearchProviderPolicy.resolveSearchTarget('a', extensions),
        'a',
      );
      expect(
        HomeSearchProviderPolicy.resolveSearchTarget(null, [_source('a')]),
        'a',
      );
      expect(
        HomeSearchProviderPolicy.sanitizeFilter(
          'Music',
          allSourcesSearchId,
          extensions,
        ),
        'track',
      );
    });
  });
}
