// Spellings of one name that differ in accents, case or punctuation.

const _accents = {
  'àáâãäåā': 'a',
  'çćč': 'c',
  'èéêëēė': 'e',
  'ìíîïī': 'i',
  'ñń': 'n',
  'òóôõöøō': 'o',
  'ùúûüū': 'u',
  'ýÿ': 'y',
  'š': 's',
  'ž': 'z',
  'œ': 'oe',
  'æ': 'ae',
  'ß': 'ss',
};

/// [text] in lower case without accents or punctuation, one space apart, so
/// `Beyoncé` and `beyonce` are one name.
String foldForMatch(String text) {
  final folded = StringBuffer();
  for (final rune in text.toLowerCase().runes) {
    final char = String.fromCharCode(rune);
    var mapped = char;
    for (final entry in _accents.entries) {
      if (entry.key.contains(char)) {
        mapped = entry.value;
        break;
      }
    }
    folded.write(mapped);
  }
  return folded
      .toString()
      .replaceAll('&', ' and ')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();
}

/// A song title as services spell it differently: without a (Remastered
/// 2009) or [Live] note and without a "- Single Version" ending.
String foldedSongTitle(String title) => foldForMatch(
  title
      .replaceAll(RegExp(r'\s*[\(\[][^\)\]]*[\)\]]'), ' ')
      .replaceAll(RegExp(r'\s+-\s+.*$'), ''),
);
