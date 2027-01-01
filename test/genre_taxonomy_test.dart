import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/providers/library_genres_provider.dart';
import 'package:mornye/utils/genre_taxonomy.dart';

List<String> _path(String name) => [
  for (final node in GenreTaxonomy.shipped.find(name)!.path) node.name,
];

Map<String, Object?> _row(String key, String name, int count) => {
  'genre_key': key,
  'genre_name': name,
  'track_count': count,
};

void main() {
  group('genre list', () {
    test('every spelling of a genre reads as the genre', () {
      for (final spelling in [
        'Post-Punk',
        'post punk',
        'POSTPUNK',
        ' Post_Punk ',
      ]) {
        expect(GenreTaxonomy.shipped.find(spelling)?.name, 'Post-Punk');
      }
      expect(GenreTaxonomy.shipped.find('R&B')?.name, 'Contemporary R&B');
      expect(
        GenreTaxonomy.shipped.find('rhythm and blues'),
        GenreTaxonomy.shipped.find('r and b'),
      );
      expect(GenreTaxonomy.shipped.find('drum & bass')?.name, 'Drum and Bass');
      expect(GenreTaxonomy.shipped.find('Not a genre at all'), isNull);
    });

    test('accents and word order do not make another genre', () {
      final taxonomy = GenreTaxonomy.shipped;
      expect(genreSpellingKey('Rock Ind\u00e9'), 'rockinde');
      expect(taxonomy.find('rock ind\u00e9')?.name, 'Indie Rock');
      expect(taxonomy.find('Rock Indie')?.name, 'Indie Rock');
      expect(taxonomy.find('indie rock')?.name, 'Indie Rock');
      expect(taxonomy.find('Op\u00e9ra')?.name, 'Opera');
      expect(taxonomy.find('\u00c9lectronique')?.name, 'Electronic');
      expect(taxonomy.find('Rap fran\u00e7ais')?.name, 'French Hip Hop');
      expect(taxonomy.find('pop/rock')?.name, 'Pop Rock');
      expect(taxonomy.find('rock & pop')?.name, 'Pop Rock');
      expect(taxonomy.find('Rock Pop Weird'), isNull);
    });

    test('a tag outside the list is placed by its main word', () {
      final taxonomy = GenreTaxonomy.shipped;
      expect(taxonomy.nearest('Symphonic Power Metal')?.name, 'Power Metal');
      expect(taxonomy.nearest('anime rock')?.name, 'Rock');
      expect(taxonomy.nearest('Odd Folk Thing')?.name, 'Folk');
      expect(taxonomy.nearest('weirdo'), isNull);
      expect(taxonomy.nearest('cool kids'), isNull);
      expect(taxonomy.nearest('seen live'), isNull);
      final genre = canonicalGenre('anime rock');
      expect((genre.node, genre.near?.name), (null, 'Rock'));
    });

    test('a genre sits under its family and genre', () {
      expect(_path('Shoegaze'), ['Rock', 'Alternative Rock', 'Shoegaze']);
      expect(_path('post punk'), ['Rock', 'Post-Punk']);
      expect(_path('Melodic Death Metal'), [
        'Metal',
        'Death Metal',
        'Melodic Death Metal',
      ]);
      expect(_path('Jungle'), ['Electronic', 'Drum and Bass', 'Jungle']);
      expect(_path('Jazz'), ['Jazz']);
    });

    test('names are unique and each one finds itself', () {
      final taxonomy = GenreTaxonomy.shipped;
      final names = [for (final node in taxonomy.all) node.name];
      expect(names.toSet(), hasLength(names.length));
      expect(taxonomy.roots.length, greaterThan(15));
      expect(names.length, greaterThan(300));
      for (final node in taxonomy.all) {
        expect(taxonomy.find(node.name), same(node), reason: node.name);
        expect(taxonomy.findByKey(node.key), same(node), reason: node.name);
      }
    });

    test('a list is read by its indent and spellings', () {
      final taxonomy = GenreTaxonomy.parse('''
# a comment
Rock | rock music
  Indie | indie rock
    Slow Indie
Pop
''');
      expect(taxonomy.roots.map((node) => node.name), ['Rock', 'Pop']);
      expect(taxonomy.find('Rock Music')?.name, 'Rock');
      expect(taxonomy.find('indie ROCK')?.depth, 1);
      expect(taxonomy.find('slow indie')?.parent?.name, 'Indie');
      expect(taxonomy.find('Rock')!.subtree.map((node) => node.name), [
        'Rock',
        'Indie',
        'Slow Indie',
      ]);
    });

    test('a tag outside the list stays as written', () {
      final genre = canonicalGenre('  Weird Folk Thing ');
      expect(
        (genre.key, genre.name, genre.node),
        ('weird folk thing', 'Weird Folk Thing', null),
      );
      expect(canonicalGenre('Shoegaze').key, 'shoegaze');
      expect(canonicalGenre('shoe gaze').key, 'shoegaze');
    });

    test('a branch key round trips', () {
      expect(genreBranchKey('rock'), 'branch:rock');
      expect(genreOfBranchKey('branch:rock'), 'rock');
      expect(genreOfBranchKey('rock'), isNull);
    });
  });

  group('genres of tags', () {
    test('give each genre once, with its path, most songs first', () {
      final labels = genreLabelsOfTags([
        'Shoegaze; Dream Pop',
        'dream-pop',
        'Rock; shoegaze',
        null,
        '',
        'Something Else',
      ]);
      expect(
        [for (final label in labels) label.name],
        ['Shoegaze', 'Dream Pop', 'Rock', 'Something Else'],
      );
      expect(labels.first.pathLabel, 'Rock › Alternative Rock › Shoegaze');
      expect(labels.first.songsKey, 'shoegaze');
      // A genre with subgenres opens its whole branch.
      expect(labels[2].songsKey, 'branch:rock');
      expect(labels.last.path, ['Something Else']);
    });

    test('keep the order of a tag when songs tie', () {
      final labels = genreLabelsOfTags(['Jazz; Blues; Folk']);
      expect(
        [for (final label in labels) label.name],
        ['Jazz', 'Blues', 'Folk'],
      );
    });
  });

  group('Library genres', () {
    test('spellings of one genre are one genre', () {
      final genres = libraryGenresFromRows([
        _row('post punk', 'Post Punk', 2),
        _row('post-punk', 'post-punk', 3),
        _row('rock; post punk', 'Rock; Post Punk', 4),
        _row('weirdo', 'Weirdo', 1),
        _row('weirdo; rock', 'Weirdo; ROCK', 1),
      ]);
      expect(
        [for (final genre in genres) (genre.key, genre.name, genre.trackCount)],
        [
          ('post-punk', 'Post-Punk', 9),
          ('rock', 'Rock', 5),
          ('weirdo', 'Weirdo', 2),
        ],
      );
    });

    test('a tag naming a genre twice counts its songs once', () {
      final genres = libraryGenresFromRows([
        _row('post punk; post-punk', 'Post Punk; Post-Punk', 3),
      ]);
      expect(genres.single.trackCount, 3);
    });

    test('the tags of a genre list every spelling it has', () {
      final tags = libraryGenreTagsFromRows([
        _row('post punk', 'Post Punk', 2),
        _row('rock; post-punk', 'Rock; Post-Punk', 4),
      ]);
      expect(tags['post-punk'], ['post punk', 'rock; post-punk']);
      expect(tags['rock'], ['rock; post-punk']);
    });
  });
}
