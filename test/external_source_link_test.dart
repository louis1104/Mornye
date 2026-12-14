import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/utils/external_source_link.dart';

Map<String, dynamic> _payload(Map<String, dynamic> extra) => {
  'id': 'https://artist.example.test/track/song',
  'name': 'Song',
  'artists': 'Artist',
  'album_name': 'Album',
  'duration_ms': 180000,
  'provider_id': 'extension.example',
  ...extra,
};

void main() {
  group('Track external URL', () {
    test('reads the page link an extension sends as external_urls', () {
      final track = Track.fromBackendMap(
        _payload({'external_urls': 'https://artist.example.test/track/song'}),
      );

      expect(track.externalUrl, 'https://artist.example.test/track/song');
    });

    test('falls back to the first web link in external_links', () {
      final track = Track.fromBackendMap(
        _payload({
          'external_links': {
            'first': 'not a link',
            'example': 'https://artist.example.test/album/a',
          },
        }),
      );

      expect(track.externalUrl, 'https://artist.example.test/album/a');
    });

    test('ignores values that are not web links', () {
      for (final value in <Object>[
        'javascript:alert(1)',
        'file:///tmp/song.mp3',
        {'spotify': 'https://open.spotify.com/track/abc'},
        '',
      ]) {
        final track = Track.fromBackendMap(_payload({'external_urls': value}));

        expect(track.externalUrl, isNull, reason: '$value');
      }
    });

    test('survives copyWith and a JSON round trip', () {
      final track = Track.fromBackendMap(
        _payload({'external_urls': 'https://artist.example.test/track/song'}),
      );

      expect(track.copyWith(name: 'Other').externalUrl, track.externalUrl);
      expect(Track.fromJson(track.toJson()).externalUrl, track.externalUrl);
    });
  });

  group('externalServiceName', () {
    test('names the site, not the subdomain', () {
      expect(externalServiceName('artist.example.test'), 'Example');
      expect(externalServiceName('example.com'), 'Example');
      expect(externalServiceName('music.apple.com'), 'Apple');
    });

    test('skips a second-level name before a country code', () {
      expect(externalServiceName('www.bbc.co.uk'), 'Bbc');
    });

    test('returns a host without dots as it is', () {
      expect(externalServiceName('localhost'), 'localhost');
    });
  });

  group('externalSourceLinkFor', () {
    test('links an extension item to its page', () {
      final track = Track.fromBackendMap(
        _payload({'external_urls': 'https://artist.example.test/track/song'}),
      );

      final link = externalSourceLinkFor(track);

      expect(link, isNotNull);
      expect(link!.serviceName, 'Example');
      expect(link.url.toString(), 'https://artist.example.test/track/song');
    });

    test('is null without a link', () {
      expect(externalSourceLinkFor(Track.fromBackendMap(_payload({}))), isNull);
    });

    test('leaves tracks the app already links to a service alone', () {
      const track = Track(
        id: 'deezer:123',
        name: 'Song',
        artistName: 'Artist',
        albumName: 'Album',
        duration: 180,
        source: 'deezer',
        externalUrl: 'https://www.deezer.com/track/123',
      );

      expect(externalSourceLinkFor(track), isNull);
    });
  });
}
