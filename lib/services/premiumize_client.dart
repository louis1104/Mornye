import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// The cloud storage of a Premiumize account, through its documented API.
/// The key is sent as a bearer token and never put into an address.
class PremiumizeException implements Exception {
  const PremiumizeException(this.message);

  final String message;

  @override
  String toString() => 'PremiumizeException: $message';
}

/// A file or a folder of the cloud storage.
class PremiumizeEntry {
  const PremiumizeEntry({
    required this.id,
    required this.name,
    required this.isFolder,
    this.size,
    this.link,
    this.mimeType,
  });

  final String id;
  final String name;
  final bool isFolder;

  /// Bytes of a file; null for a folder or when the listing gives none.
  final int? size;

  /// The address that streams a file; null for a folder.
  final String? link;
  final String? mimeType;

  bool get isAudio =>
      !isFolder &&
      ((mimeType?.startsWith('audio/') ?? false) ||
          _audioExtension.hasMatch(name));

  bool get isImage =>
      !isFolder &&
      ((mimeType?.startsWith('image/') ?? false) ||
          _imageExtension.hasMatch(name));
}

final _audioExtension = RegExp(
  r'\.(flac|mp3|m4a|aac|ogg|oga|opus|wav|aiff?|alac|wma|ape|wv)$',
  caseSensitive: false,
);
final _imageExtension = RegExp(
  r'\.(jpe?g|png|webp)$',
  caseSensitive: false,
);

/// What the account says about itself.
class PremiumizeAccount {
  const PremiumizeAccount({
    required this.customerId,
    required this.premiumUntil,
    required this.limitUsed,
  });

  final String customerId;

  /// When the premium time ends; null for a free account.
  final DateTime? premiumUntil;

  /// The fair-use part used, from 0 to 1, or null when it is not given.
  final double? limitUsed;

  bool get isPremium =>
      premiumUntil != null && premiumUntil!.isAfter(DateTime.now());
}

class PremiumizeClient {
  PremiumizeClient({required String apiKey, http.Client? client})
    : _apiKey = apiKey.trim(),
      _client = client ?? http.Client();

  final String _apiKey;
  final http.Client _client;

  static const _host = 'www.premiumize.me';

  Map<String, String> get _headers => {'Authorization': 'Bearer $_apiKey'};

  void close() => _client.close();

  Map<String, dynamic> _decode(http.Response response) {
    Object? body;
    try {
      body = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw PremiumizeException('HTTP ${response.statusCode}');
    }
    if (body is! Map) {
      throw PremiumizeException('HTTP ${response.statusCode}');
    }
    final json = Map<String, dynamic>.from(body);
    if (json['status'] != 'success') {
      final message = json['message']?.toString();
      throw PremiumizeException(
        message == null || message.isEmpty
            ? 'HTTP ${response.statusCode}'
            : message,
      );
    }
    return json;
  }

  Future<Map<String, dynamic>> _get(
    String path, [
    Map<String, String>? query,
  ]) async => _decode(
    await _client.get(Uri.https(_host, path, query), headers: _headers),
  );

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, String> fields,
  ) async => _decode(
    await _client.post(
      Uri.https(_host, path),
      headers: _headers,
      body: fields,
    ),
  );

  /// Checks the key and tells how the account stands.
  Future<PremiumizeAccount> account() async {
    final json = await _get('/api/account/info');
    final until = json['premium_until'];
    final used = json['limit_used'];
    return PremiumizeAccount(
      customerId: json['customer_id']?.toString() ?? '',
      premiumUntil: until is num
          ? DateTime.fromMillisecondsSinceEpoch(until.toInt() * 1000)
          : null,
      limitUsed: used is num ? used.toDouble() : null,
    );
  }

  /// What a folder holds; the root when [folderId] is null.
  Future<List<PremiumizeEntry>> list([String? folderId]) async {
    final json = await _get(
      '/api/folder/list',
      folderId == null ? null : {'id': folderId},
    );
    final content = json['content'];
    return [
      if (content is List)
        for (final entry in content)
          if (entry is Map && entry['id'] != null && entry['name'] != null)
            PremiumizeEntry(
              id: entry['id'].toString(),
              name: entry['name'].toString(),
              isFolder: entry['type'] == 'folder',
              size: switch (entry['size']) {
                final num bytes => bytes.toInt(),
                _ => null,
              },
              link: entry['link']?.toString(),
              mimeType: entry['mime_type']?.toString(),
            ),
    ];
  }

  /// Makes a folder and returns its id.
  Future<String> createFolder(String name, {String? parentId}) async {
    final json = await _post('/api/folder/create', {
      'name': name,
      if (parentId != null) 'parent_id': parentId,
    });
    final id = json['id']?.toString();
    if (id == null || id.isEmpty) {
      throw const PremiumizeException('The new folder has no id');
    }
    return id;
  }

  /// Sends one file into [folderId]. [data] is read once; [onSent] is told
  /// the bytes handed on so far.
  Future<void> upload({
    required String folderId,
    required String name,
    required int length,
    required Stream<List<int>> data,
    void Function(int sent)? onSent,
  }) async {
    final info = await _get('/api/folder/uploadinfo', {'id': folderId});
    final token = info['token']?.toString();
    final url = Uri.tryParse(info['url']?.toString() ?? '');
    if (token == null ||
        token.isEmpty ||
        url == null ||
        url.scheme != 'https' ||
        url.host.isEmpty) {
      throw const PremiumizeException('No upload address was given');
    }
    var sent = 0;
    final counted = onSent == null
        ? data
        : data.map((chunk) {
            sent += chunk.length;
            onSent(sent);
            return chunk;
          });
    final request = http.MultipartRequest('POST', url)
      ..fields['token'] = token
      ..files.add(
        http.MultipartFile('file', counted, length, filename: name),
      );
    final response = await http.Response.fromStream(
      await _client.send(request),
    );
    // The reply need not be JSON: a good answer that does not say it failed
    // counts as sent.
    Object? body;
    try {
      body = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      body = null;
    }
    final good = response.statusCode >= 200 && response.statusCode < 300;
    if (!good || (body is Map && body['status'] == 'error')) {
      final message = body is Map ? body['message']?.toString() : null;
      throw PremiumizeException(
        message == null || message.isEmpty
            ? 'HTTP ${response.statusCode}'
            : message,
      );
    }
  }
}
