import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/stream_probe.dart';

const _song = StreamProbeTrack(
  title: 'Blue Monday',
  artist: 'New Order',
  seconds: 450,
);

void main() {
  group('picking the listing of a song', () {
    test('takes the listing closest in length that holds the title', () {
      final index = streamProbePick(
        track: _song,
        listings: [
          (title: 'New Order - Blue Monday (Official Video)', seconds: 390),
          (title: 'New Order - Blue Monday', seconds: 449),
          (title: 'Blue Monday (Live)', seconds: 452),
        ],
      );
      expect(index, 1);
    });

    test('skips a listing of another length', () {
      expect(
        streamProbePick(
          track: _song,
          listings: [(title: 'Blue Monday', seconds: 240)],
        ),
        isNull,
      );
    });

    test('skips a listing of another song with the same length', () {
      expect(
        streamProbePick(
          track: _song,
          listings: [(title: 'Bizarre Love Triangle', seconds: 450)],
        ),
        isNull,
      );
    });

    test('ignores a listing without a length and accents or case', () {
      final index = streamProbePick(
        track: const StreamProbeTrack(
          title: 'Café del Mar',
          artist: 'Energy 52',
          seconds: 300,
        ),
        listings: [
          (title: 'CAFE DEL MAR', seconds: null),
          (title: 'energy 52 - cafe del mar', seconds: 301),
        ],
      );
      expect(index, 1);
    });
  });

  group('a stream read to its end', () {
    test('is whole when every announced byte arrived', () {
      expect(
        streamProbeComplete(receivedBytes: 4000, expectedBytes: 4000),
        isTrue,
      );
      expect(
        streamProbeComplete(receivedBytes: 3999, expectedBytes: 4000),
        isFalse,
      );
      expect(
        streamProbeComplete(receivedBytes: 10, expectedBytes: 0),
        isFalse,
      );
    });
  });
}
