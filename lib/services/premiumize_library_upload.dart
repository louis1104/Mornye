import 'dart:io';

import 'package:mornye/services/folder_path_template.dart';
import 'package:mornye/services/link/features/link_save_offline.dart';
import 'package:mornye/services/network_library_upload.dart';
import 'package:mornye/services/premiumize_client.dart';
import 'package:path/path.dart' as p;

/// The folder of the cloud storage that holds the uploaded Library.
const premiumizeLibraryFolder = 'Mornye';

/// How many songs in a row may fail before the upload stops, so a wrong key
/// or a full account does not go through the whole Library.
const premiumizeMaxFailuresInARow = 5;

/// Copies Library files to a Premiumize account under [rootName], laid out
/// like the songs on this device, never replacing a file: a name already
/// there counts as skipped.
class PremiumizeLibraryUploader {
  PremiumizeLibraryUploader({
    required this.client,
    this.rootName = premiumizeLibraryFolder,
    this.openFile = openNetworkUploadFile,
  });

  final PremiumizeClient client;
  final String rootName;
  final Future<NetworkUploadFile> Function(String path) openFile;

  /// What each folder holds, by the folder's id; the root is `''`.
  final _listings = <String, Map<String, PremiumizeEntry>>{};

  /// The folder ids of the folders met so far, by their path.
  final _folderIds = <String, String>{};

  /// Why the songs that failed did, newest last.
  final failures = <String>[];

  Future<Map<String, PremiumizeEntry>> _listing(String? folderId) async {
    final key = folderId ?? '';
    final known = _listings[key];
    if (known != null) return known;
    final entries = await client.list(folderId);
    return _listings[key] = {for (final entry in entries) entry.name: entry};
  }

  /// The id of the folder at [parts] under the root, made when missing.
  Future<String> _folder(List<String> parts) async {
    String? parent;
    var path = '';
    for (final part in parts) {
      path = '$path/$part';
      final known = _folderIds[path];
      if (known != null) {
        parent = known;
        continue;
      }
      final listing = await _listing(parent);
      final found = listing[part];
      final String id;
      if (found != null && found.isFolder) {
        id = found.id;
      } else {
        id = await client.createFolder(part, parentId: parent);
        listing[part] = PremiumizeEntry(id: id, name: part, isFolder: true);
        _listings[id] = {};
      }
      _folderIds[path] = id;
      parent = id;
    }
    return parent!;
  }

  List<String> _parts(String relativeDir) => [
    rootName,
    for (final part in relativeDir.split(RegExp(r'[/\\]')))
      if (part.trim().isNotEmpty) FolderPathTemplate.sanitizeComponent(part),
  ];

  Future<NetworkUploadResult> upload(
    List<NetworkUploadSong> songs, {
    LinkOfflineCancel? cancel,
    void Function(LinkOfflineProgress progress)? onProgress,
  }) async {
    var saved = 0, skipped = 0, failed = 0, inARow = 0;
    final uploaded = <String>[];
    for (final song in songs) {
      if (cancel?.cancelled ?? false) break;
      final done = saved + skipped + failed;
      onProgress?.call(
        LinkOfflineProgress(done: done, total: songs.length, title: song.title),
      );
      NetworkUploadFile? local;
      try {
        final parts = _parts(song.relativeDir);
        final folderId = await _folder(parts);
        final listing = await _listing(folderId);
        if (listing.containsKey(song.fileName)) {
          skipped++;
          inARow = 0;
          continue;
        }
        local = await openFile(song.path);
        final length = await local.file.length();
        await client.upload(
          folderId: folderId,
          name: song.fileName,
          length: length,
          data: local.file.openRead(),
          onSent: (sent) => onProgress?.call(
            LinkOfflineProgress(
              done: done,
              total: songs.length,
              title: song.title,
              received: sent,
              size: length,
            ),
          ),
        );
        listing[song.fileName] = PremiumizeEntry(
          id: '',
          name: song.fileName,
          isFolder: false,
          size: length,
        );
        saved++;
        inARow = 0;
        uploaded.add('${parts.join('/')}/${song.fileName}');
        await _uploadLyrics(song, folderId, listing);
      } on Object catch (error) {
        if (cancel?.cancelled ?? false) break;
        failed++;
        inARow++;
        failures.add('${song.title}: $error');
        if (inARow >= premiumizeMaxFailuresInARow) {
          throw PremiumizeException(
            'Stopped after $inARow failures in a row. Last: $error',
          );
        }
      } finally {
        try {
          await local?.release();
        } on Object {
          // A leftover temporary copy is not worth failing the song.
        }
      }
    }
    return NetworkUploadResult(
      saved: saved,
      skipped: skipped,
      failed: failed,
      cancelled: cancel?.cancelled ?? false,
      uploaded: uploaded,
    );
  }

  /// A `.lrc` beside the file goes along; it is optional, so a failure
  /// leaves the song uploaded.
  Future<void> _uploadLyrics(
    NetworkUploadSong song,
    String folderId,
    Map<String, PremiumizeEntry> listing,
  ) async {
    if (song.path.contains('://')) return;
    try {
      final lyrics = File(p.setExtension(song.path, '.lrc'));
      final name = p.setExtension(song.fileName, '.lrc');
      if (listing.containsKey(name) || !await lyrics.exists()) return;
      final length = await lyrics.length();
      await client.upload(
        folderId: folderId,
        name: name,
        length: length,
        data: lyrics.openRead(),
      );
      listing[name] = PremiumizeEntry(
        id: '',
        name: name,
        isFolder: false,
        size: length,
      );
    } on Object {
      // Kept on this device only.
    }
  }
}
