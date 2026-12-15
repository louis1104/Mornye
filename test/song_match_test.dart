import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/utils/song_match.dart';

void main() {
  group('artists', () {
    test('a credit line splits into folded names', () {
      expect(artistKeys('Beyoncé feat. Jay-Z'), ['beyonce', 'jay z']);
      expect(artistKeys('Simon & Garfunkel'), ['simon', 'garfunkel']);
      expect(artistKeys('A x B'), ['a', 'b']);
      expect(firstArtistKey('Sigur Rós, Hilmar'), 'sigur ros');
      expect(firstArtistKey(''), '');
    });

    test('a solo credit matches the same name in a duet', () {
      expect(artistsOverlap('Daft Punk', 'Daft Punk feat. Pharrell'), isTrue);
      expect(artistsOverlap('Pharrell Williams', 'Daft Punk'), isFalse);
      expect(artistsOverlap('', 'Daft Punk'), isFalse);
    });
  });

  group('isSameSong', () {
    bool same(String a, String artistA, String b, String artistB) => isSameSong(
      title: a,
      artist: artistA,
      otherTitle: b,
      otherArtist: artistB,
    );

    test('notes on the title do not make another song', () {
      expect(same('Halo', 'Beyoncé', 'Halo (Remastered)', 'Beyonce'), isTrue);
      expect(
        same('Idioteque', 'Radiohead', 'Idioteque - 2009', 'Radiohead'),
        isTrue,
      );
    });

    test('another title or another artist is another song', () {
      expect(same('Halo', 'Beyoncé', 'Halo', 'Texas'), isFalse);
      expect(same('Halo', 'Beyoncé', 'Halo Effect', 'Beyoncé'), isFalse);
    });

    test('an ISRC decides when both listings have one', () {
      expect(
        isSameSong(
          title: 'A',
          artist: 'B',
          isrc: 'us123',
          otherTitle: 'Totally different',
          otherArtist: 'Someone else',
          otherIsrc: 'US123',
        ),
        isTrue,
      );
      expect(
        isSameSong(
          title: 'Halo',
          artist: 'Beyoncé',
          isrc: 'US123',
          otherTitle: 'Halo',
          otherArtist: 'Beyoncé',
          otherIsrc: 'US999',
        ),
        isFalse,
      );
    });
  });

  group('withinOneEdit', () {
    test('one slip is tolerated, two are not', () {
      expect(withinOneEdit('radiohead', 'radiohed'), isTrue);
      expect(withinOneEdit('radiohead', 'radiohaed'), isTrue);
      expect(withinOneEdit('radiohead', 'radiohcad'), isTrue);
      expect(withinOneEdit('radiohead', 'radiohxxd'), isFalse);
      expect(withinOneEdit('radiohead', 'radio'), isFalse);
      expect(withinOneEdit('same', 'same'), isTrue);
    });
  });

  group('searchPlausibility', () {
    test('every typed word found makes a full match', () {
      expect(
        searchPlausibility(
          'daft punk around',
          name: 'Around the World',
          artist: 'Daft Punk',
        ),
        1,
      );
    });

    test('the last word may still be unfinished', () {
      expect(
        searchPlausibility('radioh', name: 'Creep', artist: 'Radiohead'),
        1,
      );
    });

    test('a word with a slip still counts', () {
      expect(
        searchPlausibility(
          'radiohed creep',
          name: 'Creep',
          artist: 'Radiohead',
        ),
        1,
      );
    });

    test('unrelated listings score low', () {
      expect(
        searchPlausibility('karma police', name: 'Halo', artist: 'Beyoncé'),
        0,
      );
      expect(
        searchPlausibility(
          'karma police',
          name: 'Karma Chameleon',
          artist: 'Culture Club',
        ),
        0.5,
      );
    });

    test('the genre and label can answer the search too', () {
      expect(
        searchPlausibility(
          'shoegaze',
          name: 'Souvlaki',
          artist: 'Slowdive',
          extra: 'Shoegaze Creation',
        ),
        1,
      );
    });

    test('an empty search is plausible for everything', () {
      expect(searchPlausibility('  ', name: 'x'), 1);
    });
  });

  group('exactnessBonus', () {
    test('the title or the artist and title as typed get a bonus', () {
      expect(exactnessBonus('creep', name: 'Creep', artist: 'Radiohead'), 0.4);
      expect(
        exactnessBonus('radiohead creep', name: 'Creep', artist: 'Radiohead'),
        0.4,
      );
      expect(exactnessBonus('cre', name: 'Creep', artist: 'Radiohead'), 0.15);
      expect(exactnessBonus('halo', name: 'Creep', artist: 'Radiohead'), 0);
      expect(exactnessBonus('', name: 'Creep'), 0);
    });
  });
}
