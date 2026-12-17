import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mornye/services/premiumize_client.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

void main() {
  group('PremiumizeClient', () {
    test('sends the key as a bearer token, never in the address', () async {
      late http.Request seen;
      final client = PremiumizeClient(
        apiKey: ' secret-key ',
        client: MockClient((request) async {
          seen = request;
          return _json({
            'status': 'success',
            'customer_id': '42',
            'premium_until': 4102444800,
            'limit_used': 0.25,
          });
        }),
      );
      final account = await client.account();
      expect(seen.headers['Authorization'], 'Bearer secret-key');
      expect(seen.url.toString(), isNot(contains('secret-key')));
      expect(seen.url.path, '/api/account/info');
      expect(account.customerId, '42');
      expect(account.isPremium, isTrue);
      expect(account.limitUsed, 0.25);
    });

    test('a free account has no premium time', () async {
      final client = PremiumizeClient(
        apiKey: 'k',
        client: MockClient(
          (_) async => _json({
            'status': 'success',
            'customer_id': 7,
            'premium_until': null,
          }),
        ),
      );
      final account = await client.account();
      expect(account.isPremium, isFalse);
      expect(account.customerId, '7');
    });

    test('an error answer says why', () async {
      final client = PremiumizeClient(
        apiKey: 'k',
        client: MockClient(
          (_) async => _json({'status': 'error', 'message': 'Bad key'}),
        ),
      );
      await expectLater(
        client.account(),
        throwsA(
          isA<PremiumizeException>().having(
            (e) => e.message,
            'message',
            'Bad key',
          ),
        ),
      );
    });

    test('an answer that is not JSON names the status', () async {
      final client = PremiumizeClient(
        apiKey: 'k',
        client: MockClient((_) async => http.Response('<html>', 502)),
      );
      await expectLater(
        client.account(),
        throwsA(
          isA<PremiumizeException>().having(
            (e) => e.message,
            'message',
            'HTTP 502',
          ),
        ),
      );
    });

    test('a listing tells folders, audio, images and links apart', () async {
      late Uri url;
      final client = PremiumizeClient(
        apiKey: 'k',
        client: MockClient((request) async {
          url = request.url;
          return _json({
            'status': 'success',
            'content': [
              {'id': 'f1', 'name': 'Album', 'type': 'folder'},
              {
                'id': 'a1',
                'name': '01 One.flac',
                'type': 'file',
                'size': 1234,
                'mime_type': 'audio/flac',
                'link': 'https://cdn.example/a1',
              },
              {'id': 'i1', 'name': 'cover.jpg', 'type': 'file'},
              {'id': 'n1', 'name': 'notes.txt', 'type': 'file'},
              {'name': 'no id'},
            ],
          });
        }),
      );
      final entries = await client.list('root1');
      expect(url.queryParameters['id'], 'root1');
      expect(entries.map((e) => e.name), [
        'Album',
        '01 One.flac',
        'cover.jpg',
        'notes.txt',
      ]);
      expect(entries[0].isFolder, isTrue);
      expect(entries[1].isAudio, isTrue);
      expect(entries[1].size, 1234);
      expect(entries[1].link, 'https://cdn.example/a1');
      expect(entries[2].isImage, isTrue);
      expect(entries[3].isAudio, isFalse);
    });

    test('a folder is made under its parent', () async {
      late Map<String, String> fields;
      final client = PremiumizeClient(
        apiKey: 'k',
        client: MockClient((request) async {
          fields = request.bodyFields;
          return _json({'status': 'success', 'id': 'new1'});
        }),
      );
      expect(await client.createFolder('Mornye', parentId: 'p'), 'new1');
      expect(fields, {'name': 'Mornye', 'parent_id': 'p'});
    });

    test('an upload asks for an address, then sends the file there', () async {
      final calls = <String>[];
      late String uploadBody;
      final client = PremiumizeClient(
        apiKey: 'k',
        client: MockClient((request) async {
          calls.add('${request.method} ${request.url.host}${request.url.path}');
          if (request.url.path == '/api/folder/uploadinfo') {
            expect(request.url.queryParameters['id'], 'dir1');
            return _json({
              'status': 'success',
              'token': 'one-time',
              'url': 'https://upload.example/up',
            });
          }
          uploadBody = latin1.decode(request.bodyBytes);
          expect(request.headers['Authorization'], isNull);
          return _json({'status': 'success'});
        }),
      );
      final sent = <int>[];
      await client.upload(
        folderId: 'dir1',
        name: 'song.flac',
        length: 5,
        data: Stream.value([1, 2, 3, 4, 5]),
        onSent: sent.add,
      );
      expect(calls, [
        'GET www.premiumize.me/api/folder/uploadinfo',
        'POST upload.example/up',
      ]);
      expect(uploadBody, contains('name="token"'));
      expect(uploadBody, contains('one-time'));
      expect(uploadBody, contains('name="file"; filename="song.flac"'));
      expect(sent, [5]);
    });

    test('an upload address that is not https is refused', () async {
      final client = PremiumizeClient(
        apiKey: 'k',
        client: MockClient(
          (_) async => _json({
            'status': 'success',
            'token': 't',
            'url': 'http://upload.example/up',
          }),
        ),
      );
      await expectLater(
        client.upload(
          folderId: 'd',
          name: 'a',
          length: 1,
          data: Stream.value([1]),
        ),
        throwsA(isA<PremiumizeException>()),
      );
    });

    test('an upload that the server refuses fails', () async {
      final client = PremiumizeClient(
        apiKey: 'k',
        client: MockClient((request) async {
          if (request.url.path == '/api/folder/uploadinfo') {
            return _json({
              'status': 'success',
              'token': 't',
              'url': 'https://upload.example/up',
            });
          }
          return _json({'status': 'error', 'message': 'Full'});
        }),
      );
      await expectLater(
        client.upload(
          folderId: 'd',
          name: 'a',
          length: 1,
          data: Stream.value([1]),
        ),
        throwsA(
          isA<PremiumizeException>().having((e) => e.message, 'm', 'Full'),
        ),
      );
    });
  });
}
