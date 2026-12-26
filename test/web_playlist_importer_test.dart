import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/web_playlist_importer.dart';

void main() {
  test('reads the song list from a Spotify embed page', () {
    final data = {
      'props': {
        'pageProps': {
          'state': {
            'data': {
              'entity': {
                'name': 'Mix',
                'trackList': [
                  {'title': 'One', 'subtitle': 'Artist A', 'duration': 201000},
                  {'title': '', 'subtitle': 'x'},
                ],
              },
            },
          },
        },
      },
    };
    final html =
        '<html><script id="__NEXT_DATA__" type="application/json">'
        '${jsonEncode(data)}</script></html>';
    final playlist = WebPlaylistImporter.parseSpotifyEmbed(html);
    expect(playlist?.name, 'Mix');
    expect(playlist?.tracks.single.name, 'One');
    expect(playlist?.tracks.single.artistName, 'Artist A');
    expect(playlist?.tracks.single.duration, 201);
  });

  test('a page without a song list gives nothing', () {
    expect(WebPlaylistImporter.parseSpotifyEmbed('<html></html>'), isNull);
  });

  test('reads a Deezer playlist through its public pages', () async {
    final importer = WebPlaylistImporter(
      get: (url) async => url.path.endsWith('/tracks')
          ? jsonEncode({
              'data': [
                {
                  'title': 'Song',
                  'duration': 180,
                  'artist': {'name': 'Band'},
                  'album': {'title': 'LP'},
                },
              ],
            })
          : jsonEncode({'title': 'Deezer mix'}),
    );
    final playlist = await importer.fetch('https://www.deezer.com/playlist/42');
    expect(playlist?.name, 'Deezer mix');
    expect(playlist?.tracks.single.albumName, 'LP');
  });

  test('only Spotify and Deezer links are handled', () {
    expect(
      WebPlaylistImporter.canHandle(
        'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=a',
      ),
      isTrue,
    );
    expect(WebPlaylistImporter.canHandle('https://example.com/p/1'), isFalse);
  });
}
