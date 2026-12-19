import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/controllers/import_opened_audio.dart';

void main() {
  test('a file inside a Library folder adds nothing', () {
    expect(
      foldersToAddForFiles(['/music/a/b.flac'], ['/music']),
      isEmpty,
    );
  });

  test('a file outside every folder adds its own folder once', () {
    expect(
      foldersToAddForFiles(
        ['/dl/one.mp3', '/dl/two.mp3'],
        ['/music'],
      ),
      ['/dl'],
    );
  });

  test('content links and cache copies are not added', () {
    expect(
      foldersToAddForFiles(
        ['content://x/y', '/tmp/cache/z.mp3'],
        const [],
        ignoredRoots: ['/tmp/cache'],
      ),
      isEmpty,
    );
  });
}
