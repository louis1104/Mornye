import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/public_preview_finder.dart';

String _deezer(List<Map<String, Object?>> rows) => jsonEncode({'data': rows});

Map<String, Object?> _deezerRow(
  String title,
  String artist,
  String? preview, {
  String album = 'Some album',
}) => {
  'title': title,
  'artist': {'name': artist},
  'album': {'title': album},
  'preview': preview ?? '',
};

String _itunes(List<Map<String, Object?>> rows) =>
    jsonEncode({'resultCount': rows.length, 'results': rows});

void main() {
  test('the first catalogue with the same song gives its preview', () async {
    final asked = <Uri>[];
    final finder = PublicPreviewFinder(
      get: (url) async {
        asked.add(url);
        if (url.host == 'api.deezer.com') {
          return _deezer([
            _deezerRow(
              'Creep (Live)',
              'Someone Else',
              'https://x.test/live.mp3',
            ),
            _deezerRow('Creep', 'Radiohead', 'https://x.test/creep.mp3'),
          ]);
        }
        return _itunes([]);
      },
    );
    final link = await finder.findSong(title: 'Creep', artist: 'Radiohead');
    expect(link, 'https://x.test/creep.mp3');
    expect(asked.any((url) => url.host == 'api.deezer.com'), isTrue);
  });

  test('a namesake or a cover is never taken for the song', () async {
    final finder = PublicPreviewFinder(
      get: (url) async => url.host == 'api.deezer.com'
          ? _deezer([
              _deezerRow('Creep', 'Tribute Band', 'https://x.test/a.mp3'),
            ])
          : _itunes([
              {
                'trackName': 'Creep',
                'artistName': 'Another Act',
                'previewUrl': 'https://x.test/b.m4a',
              },
            ]),
    );
    expect(
      await finder.findSong(title: 'Creep', artist: 'Radiohead'),
      isNull,
    );
  });

  test('the second catalogue answers when the first has no preview', () async {
    final finder = PublicPreviewFinder(
      get: (url) async => url.host == 'api.deezer.com'
          ? _deezer([_deezerRow('Creep', 'Radiohead', null)])
          : _itunes([
              {
                'trackName': 'Creep',
                'artistName': 'Radiohead',
                'collectionName': 'Pablo Honey',
                'previewUrl': 'https://x.test/creep.m4a',
              },
            ]),
    );
    expect(
      await finder.findSong(title: 'Creep', artist: 'Radiohead'),
      'https://x.test/creep.m4a',
    );
  });

  test('an ISRC is looked up directly', () async {
    final asked = <Uri>[];
    final finder = PublicPreviewFinder(
      get: (url) async {
        asked.add(url);
        if (url.path.contains('isrc:')) {
          return jsonEncode({
            'title': 'Anything',
            'preview': 'https://x.test/by-isrc.mp3',
          });
        }
        return _deezer([]);
      },
    );
    final link = await finder.findSong(
      title: 'Creep',
      artist: 'Radiohead',
      isrc: 'gbaym9200001',
    );
    expect(link, 'https://x.test/by-isrc.mp3');
    expect(asked.first.path, '/track/isrc:GBAYM9200001');
  });

  test('an album gives the preview of one of its songs', () async {
    final finder = PublicPreviewFinder(
      get: (url) async => url.host == 'api.deezer.com'
          ? _deezer([
              _deezerRow(
                'Creep',
                'Radiohead',
                'https://x.test/other.mp3',
                album: 'The Bends',
              ),
              _deezerRow(
                'Anyone Can Play Guitar',
                'Radiohead',
                'https://x.test/guitar.mp3',
                album: 'Pablo Honey (Deluxe Edition)',
              ),
            ])
          : _itunes([]),
    );
    expect(
      await finder.findAlbum(album: 'Pablo Honey', artist: 'Radiohead'),
      'https://x.test/guitar.mp3',
    );
  });

  test('nothing found is null, an unreachable network is an error', () async {
    final empty = PublicPreviewFinder(
      get: (url) async =>
          url.host == 'api.deezer.com' ? _deezer([]) : _itunes([]),
    );
    expect(await empty.findSong(title: 'Creep', artist: 'Radiohead'), isNull);

    final offline = PublicPreviewFinder(get: (url) async => null);
    expect(
      offline.findSong(title: 'Creep', artist: 'Radiohead'),
      throwsStateError,
    );
  });

  test('a blank title is not searched', () async {
    final finder = PublicPreviewFinder(
      get: (url) async => fail('no request expected'),
    );
    expect(await finder.findSong(title: '  ', artist: 'Radiohead'), isNull);
  });
}
