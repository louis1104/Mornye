import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/preview_player_provider.dart';

Track _track({String name = 'Song', String artist = 'Artist', String? isrc}) {
  return Track(
    id: 'id-1',
    name: name,
    artistName: artist,
    albumName: 'Album',
    duration: 180,
    isrc: isrc,
  );
}

void main() {
  group('previewTrackKey', () {
    test('uses the ISRC when the song has one', () {
      expect(
        previewTrackKey(_track(isrc: ' gbaaa2400001 ')),
        'isrc:GBAAA2400001',
      );
    });

    test('files the same song from two sources under one key by ISRC', () {
      final fromOne = _track(name: 'Song', isrc: 'GBAAA2400001');
      final fromTwo = _track(name: 'Song (Remastered)', isrc: 'GBAAA2400001');

      expect(previewTrackKey(fromOne), previewTrackKey(fromTwo));
    });

    test('falls back to the title and artists without an ISRC', () {
      expect(
        previewTrackKey(_track(name: '  Some   Song ', artist: 'The  ARTIST')),
        'song:some song|the artist',
      );
    });

    test('keeps different songs apart', () {
      expect(
        previewTrackKey(_track(name: 'One')),
        isNot(previewTrackKey(_track(name: 'Two'))),
      );
    });
  });
}
