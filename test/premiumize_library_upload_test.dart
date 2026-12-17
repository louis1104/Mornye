import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mornye/services/link/features/link_save_offline.dart';
import 'package:mornye/services/network_library_upload.dart';
import 'package:mornye/services/premiumize_client.dart';
import 'package:mornye/services/premiumize_library_upload.dart';

/// A small stand-in for the account's storage.
class _Cloud {
  /// folder id -> {name -> entry json}
  final folders = <String, Map<String, Map<String, Object?>>>{'': {}};
  var _next = 0;
  final created = <String>[];
  final uploads = <String>[];
  bool failUploads = false;

  http.Response _json(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status);

  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path;
    if (path == '/api/folder/list') {
      final id = request.url.queryParameters['id'] ?? '';
      final listing = folders[id] ?? {};
      return _json({'status': 'success', 'content': listing.values.toList()});
    }
    if (path == '/api/folder/create') {
      final name = request.bodyFields['name']!;
      final parent = request.bodyFields['parent_id'] ?? '';
      final id = 'f${_next++}';
      folders[parent]![name] = {'id': id, 'name': name, 'type': 'folder'};
      folders[id] = {};
      created.add(name);
      return _json({'status': 'success', 'id': id});
    }
    if (path == '/api/folder/uploadinfo') {
      return _json({
        'status': 'success',
        'token': request.url.queryParameters['id'],
        'url': 'https://upload.example/up',
      });
    }
    if (request.url.host == 'upload.example') {
      if (failUploads) {
        return _json({'status': 'error', 'message': 'Full'});
      }
      final body = latin1.decode(request.bodyBytes);
      final folder = RegExp(r'name="token"\r\n\r\n([^\r]*)').firstMatch(body)!;
      final name = RegExp(r'filename="([^"]*)"').firstMatch(body)!.group(1)!;
      folders[folder.group(1)!]![name] = {
        'id': 'u${_next++}',
        'name': name,
        'type': 'file',
      };
      uploads.add(name);
      return _json({'status': 'success'});
    }
    return _json({'status': 'error', 'message': 'unknown'}, 404);
  }
}

NetworkUploadSong _song(String path, String dir, String name) =>
    NetworkUploadSong(
      path: path,
      title: name,
      relativeDir: dir,
      fileName: name,
    );

void main() {
  late Directory tmp;
  late _Cloud cloud;
  late PremiumizeClient client;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('premiumize-upload-test');
    cloud = _Cloud();
    client = PremiumizeClient(apiKey: 'k', client: MockClient(cloud.handle));
  });

  tearDown(() async {
    client.close();
    await tmp.delete(recursive: true);
  });

  Future<String> file(String name, [String text = 'audio']) async {
    final f = File('${tmp.path}/$name');
    await f.writeAsString(text);
    return f.path;
  }

  test(
    'songs go under the Mornye folder in the folders of the device',
    () async {
      final a = await file('one.flac');
      final b = await file('two.flac');
      final c = await file('three.flac');
      final result = await PremiumizeLibraryUploader(client: client).upload([
        _song(a, 'Artist/Album', 'one.flac'),
        _song(b, 'Artist/Album', 'two.flac'),
        _song(c, 'Artist/Other', 'three.flac'),
      ]);
      expect(result.saved, 3);
      expect(result.failed, 0);
      expect(result.uploaded, [
        'Mornye/Artist/Album/one.flac',
        'Mornye/Artist/Album/two.flac',
        'Mornye/Artist/Other/three.flac',
      ]);
      // Each folder is made once.
      expect(cloud.created, ['Mornye', 'Artist', 'Album', 'Other']);
      expect(cloud.uploads, ['one.flac', 'two.flac', 'three.flac']);
    },
  );

  test('a name already there is skipped, even by a new run', () async {
    final a = await file('one.flac');
    final songs = [_song(a, 'Artist/Album', 'one.flac')];
    await PremiumizeLibraryUploader(client: client).upload(songs);
    final again = await PremiumizeLibraryUploader(client: client).upload(songs);
    expect(again.saved, 0);
    expect(again.skipped, 1);
    expect(cloud.uploads, ['one.flac']);
    expect(cloud.created, ['Mornye', 'Artist', 'Album']);
  });

  test('a lyrics file beside a song goes along', () async {
    final a = await file('one.flac');
    await file('one.lrc', '[00:01.00]hi');
    await PremiumizeLibraryUploader(
      client: client,
    ).upload([_song(a, 'A', 'one.flac')]);
    expect(cloud.uploads, ['one.flac', 'one.lrc']);
  });

  test('characters a folder name cannot hold are replaced', () async {
    final a = await file('one.flac');
    final result = await PremiumizeLibraryUploader(
      client: client,
    ).upload([_song(a, 'AC/DC: Live?/Back', 'one.flac')]);
    expect(result.saved, 1);
    expect(result.uploaded.single, startsWith('Mornye/AC'));
    expect(cloud.created.any((n) => n.contains(':') || n.contains('?')), false);
  });

  test('a missing file fails that song only', () async {
    final a = await file('one.flac');
    final result = await PremiumizeLibraryUploader(client: client).upload([
      _song('${tmp.path}/gone.flac', 'A', 'gone.flac'),
      _song(a, 'A', 'one.flac'),
    ]);
    expect(result.failed, 1);
    expect(result.saved, 1);
  });

  test('the upload stops after failures in a row', () async {
    cloud.failUploads = true;
    final songs = [
      for (var i = 0; i < 8; i++) _song(await file('s$i.flac'), 'A', 's$i'),
    ];
    final uploader = PremiumizeLibraryUploader(client: client);
    await expectLater(
      uploader.upload(songs),
      throwsA(isA<PremiumizeException>()),
    );
    expect(uploader.failures, hasLength(premiumizeMaxFailuresInARow));
  });

  test('a cancelled upload leaves the rest', () async {
    final songs = [
      for (var i = 0; i < 3; i++) _song(await file('s$i.flac'), 'A', 's$i'),
    ];
    final cancel = LinkOfflineCancel();
    final result = await PremiumizeLibraryUploader(client: client).upload(
      songs,
      cancel: cancel,
      onProgress: (progress) {
        if (progress.done == 1) cancel.cancel();
      },
    );
    expect(result.cancelled, isTrue);
    expect(result.saved, lessThan(3));
  });
}
