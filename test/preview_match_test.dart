import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/utils/name_fold.dart';

void main() {
  test('names compare without accents, case or punctuation', () {
    expect(foldForMatch('Beyoncé'), foldForMatch('BEYONCE'));
    expect(foldForMatch('Simon & Garfunkel'), 'simon and garfunkel');
    expect(foldForMatch("  Guns N' Roses "), 'guns n roses');
    expect(foldForMatch('Sigur Rós'), 'sigur ros');
  });

  test('a song title loses the notes services add to it', () {
    expect(foldedSongTitle('Halo (Remastered 2009)'), 'halo');
    expect(foldedSongTitle('Halo'), 'halo');
    expect(foldedSongTitle('Idioteque - 2009 Remaster'), 'idioteque');
    expect(foldedSongTitle('Creep [Live at the BBC]'), 'creep');
    expect(foldedSongTitle('Karma Police'), 'karma police');
    // A bracketed note goes wherever it stands.
    expect(foldedSongTitle('(Nothing But) Flowers'), 'flowers');
  });
}
