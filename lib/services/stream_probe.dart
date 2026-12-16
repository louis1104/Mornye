import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:mornye/utils/name_fold.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// A song of the Library to look for a full-length stream of.
class StreamProbeTrack {
  const StreamProbeTrack({
    required this.title,
    required this.artist,
    required this.seconds,
  });

  final String title;
  final String artist;

  /// The length of the song's own file.
  final int seconds;
}

/// How far a found stream goes.
enum StreamProbeVerdict {
  /// The listing is as long as the song and every byte of it arrived.
  full,

  /// A listing was found but no one of them is as long as the song.
  wrongLength,

  /// The stream ended before the size it announced.
  truncated,

  /// Nothing the search returned looks like the song.
  noMatch,

  /// Searching or reading failed.
  failed,
}

class StreamProbeResult {
  const StreamProbeResult({
    required this.track,
    required this.verdict,
    this.foundTitle,
    this.foundSeconds,
    this.client,
    this.receivedBytes = 0,
    this.expectedBytes = 0,
    this.note,
  });

  final StreamProbeTrack track;
  final StreamProbeVerdict verdict;
  final String? foundTitle;
  final int? foundSeconds;

  /// The way the stream was opened.
  final String? client;
  final int receivedBytes;
  final int expectedBytes;
  final String? note;
}

/// How far a listing's length may be from the song's own, in seconds.
const streamProbeLengthSlack = 3;

/// The listing of [lengths] whose length is closest to [seconds] and within
/// [streamProbeLengthSlack], as its index, or null. A listing's title must
/// also hold the song's folded title, so a different song of the same length
/// does not count.
@visibleForTesting
int? streamProbePick({
  required StreamProbeTrack track,
  required List<({String title, int? seconds})> listings,
}) {
  final wanted = foldedSongTitle(track.title);
  int? best;
  var bestGap = streamProbeLengthSlack + 1;
  for (final (index, listing) in listings.indexed) {
    final seconds = listing.seconds;
    if (seconds == null || wanted.isEmpty) continue;
    if (!foldForMatch(listing.title).contains(wanted)) continue;
    final gap = (seconds - track.seconds).abs();
    if (gap < bestGap) {
      best = index;
      bestGap = gap;
    }
  }
  return best;
}

/// Whether [receivedBytes] is the whole stream of [expectedBytes].
@visibleForTesting
bool streamProbeComplete({
  required int receivedBytes,
  required int expectedBytes,
}) => expectedBytes > 0 && receivedBytes >= expectedBytes;

/// Looks for a full-length stream of a song and reads it to the end, to see
/// whether a streaming source gives the whole song and not a part of it.
class StreamProbe {
  StreamProbe({YoutubeExplode? client}) : _yt = client ?? YoutubeExplode();

  final YoutubeExplode _yt;

  void close() => _yt.close();

  Future<StreamProbeResult> run(StreamProbeTrack track) async {
    var step = 'search';
    try {
      final found = await _yt.search.search('${track.artist} ${track.title}');
      final listings = [
        for (final video in found.take(8))
          (title: video.title, seconds: video.duration?.inSeconds),
      ];
      final index = streamProbePick(track: track, listings: listings);
      if (index == null) {
        final anyTitle = listings.any(
          (l) => foldForMatch(l.title).contains(foldedSongTitle(track.title)),
        );
        return StreamProbeResult(
          track: track,
          verdict: anyTitle
              ? StreamProbeVerdict.wrongLength
              : StreamProbeVerdict.noMatch,
          note: listings.isEmpty ? 'The search returned nothing' : null,
        );
      }
      final video = found[index];
      step = 'stream list';
      final manifest = await _yt.videos.streams.getManifest(
        video.id,
        ytClients: [YoutubeApiClient.androidVr, YoutubeApiClient.safari],
      );
      AudioOnlyStreamInfo? best;
      for (final info in manifest.audioOnly) {
        if (best == null ||
            info.bitrate.bitsPerSecond > best.bitrate.bitsPerSecond) {
          best = info;
        }
      }
      if (best == null) {
        return StreamProbeResult(
          track: track,
          verdict: StreamProbeVerdict.failed,
          foundTitle: video.title,
          foundSeconds: video.duration?.inSeconds,
          note: 'The video lists no audio stream',
        );
      }
      final expected = best.size.totalBytes;
      step = 'download';
      var received = 0;
      await for (final chunk in _yt.videos.streams.get(best)) {
        received += chunk.length;
      }
      return StreamProbeResult(
        track: track,
        verdict:
            streamProbeComplete(
              receivedBytes: received,
              expectedBytes: expected,
            )
            ? StreamProbeVerdict.full
            : StreamProbeVerdict.truncated,
        foundTitle: video.title,
        foundSeconds: video.duration?.inSeconds,
        client:
            '${best.container.name} '
            '${best.bitrate.kiloBitsPerSecond.round()} kbps',
        receivedBytes: received,
        expectedBytes: expected,
      );
    } on Object catch (error) {
      return StreamProbeResult(
        track: track,
        verdict: StreamProbeVerdict.failed,
        note: '$step: ${error.toString().split('\n').first}',
      );
    }
  }
}
