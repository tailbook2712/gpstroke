import 'package:flutter_test/flutter_test.dart';
import 'package:walk_tracker_app/operation_log/creation_session_log.dart';
import 'package:walk_tracker_app/operation_log/operation_log.dart';

/// 書き込む代わりに、記録を手元にためる
class _MemorySink implements OperationLogSink {
  final List<({String userId, String artworkId, Map<String, dynamic> event})>
      written = [];

  List<Map<String, dynamic>> get events => [for (final w in written) w.event];

  /// 書いた作品の ID（記録の順）
  List<String> get artworkIds => [for (final w in written) w.artworkId];

  @override
  void write(String userId, String artworkId, Map<String, dynamic> event) {
    written.add((userId: userId, artworkId: artworkId, event: event));
  }
}

/// 書き込みに失敗する
class _ThrowingSink implements OperationLogSink {
  @override
  void write(String userId, String artworkId, Map<String, dynamic> event) {
    throw StateError('書き込めない');
  }
}

void main() {
  late _MemorySink sink;
  late DateTime clock;

  setUp(() {
    sink = _MemorySink();
    clock = DateTime.utc(2026, 12, 30, 9);
    OperationLog.sink = sink;
    OperationLog.currentUserId = () => 'user1';
    OperationLog.now = () => clock;
    OperationLog.setAppVersionForTesting('1.0.0+8');
  });

  tearDown(() {
    // 開いたままの制作の回を、次のテストに持ち越さない
    CreationSessionLog.current?.end(CreationEndReason.closed);
  });

  group('OperationLog', () {
    test('作品の所に書き、種類・端末の時刻・アプリの版・記録の形の版を付け、null の項目は入れない', () {
      OperationLog.log('artwork_1', 'stroke_placed',
          {'trajectoryId': 't1', 'listIndex': null});
      expect(sink.written.single.userId, 'user1');
      expect(sink.written.single.artworkId, 'artwork_1');
      // 作品 ID は書く所で分かるので、項目には入れない
      expect(sink.events.single, {
        'trajectoryId': 't1',
        'type': 'stroke_placed',
        'clientAt': clock.millisecondsSinceEpoch,
        'schemaVersion': OperationLog.schemaVersion,
        'appVersion': '1.0.0+8',
      });
    });

    test('アプリの版が取れないときは、版の項目を入れない', () {
      OperationLog.setAppVersionForTesting(null);
      OperationLog.log('artwork_1', 'artwork_deleted');
      expect(sink.events.single.containsKey('appVersion'), isFalse);
      expect(sink.events.single['schemaVersion'], OperationLog.schemaVersion);
    });

    test('ログインしていないときは残さない', () {
      OperationLog.currentUserId = () => null;
      OperationLog.log('artwork_1', 'artwork_deleted');
      expect(sink.written, isEmpty);
    });

    test('書き込みに失敗しても、呼び出した側に例外を出さない', () {
      OperationLog.sink = _ThrowingSink();
      expect(() => OperationLog.log('artwork_1', 'artwork_deleted'),
          returnsNormally);
    });

    test('結びつける ID は英数字 20 文字で、毎回違う', () {
      final a = OperationLog.newId();
      final b = OperationLog.newId();
      expect(a, matches(RegExp(r'^[A-Za-z0-9]{20}$')));
      expect(a, isNot(b));
    });
  });

  group('CreationSessionLog', () {
    test('始まりから終わりまで、作品の所に、同じ回の ID と通し番号を付けて書く', () {
      final session = CreationSessionLog.start('artwork_1', {'startKind': 'new'});
      expect(CreationSessionLog.current, same(session));
      session.log('stroke_placed', {'trajectoryId': 't1'});
      clock = clock.add(const Duration(minutes: 3));
      session.end(CreationEndReason.savedDraft, {'draftId': 'd1'});

      expect(sink.events.map((e) => e['type']),
          ['creation_started', 'stroke_placed', 'creation_ended']);
      expect(sink.events.map((e) => e['seq']), [0, 1, 2]);
      expect(
          sink.events.map((e) => e['creationSessionId']).toSet(), {session.id});
      expect(sink.artworkIds.toSet(), {'artwork_1'});
      expect(sink.events.any((e) => e.containsKey('artworkId')), isFalse);
      expect(session.artworkId, 'artwork_1');
      expect(sink.events.first['startKind'], 'new');
      final ended = sink.events.last;
      expect(ended['reason'], 'savedDraft');
      expect(ended['draftId'], 'd1');
      expect(ended['durationMs'], const Duration(minutes: 3).inMilliseconds);
      expect(CreationSessionLog.current, isNull);
    });

    test('終わった後の記録と、2 回目の終わりは残さない', () {
      final session = CreationSessionLog.start('artwork_1');
      session.end(CreationEndReason.savedArtwork);
      session.log('stroke_placed');
      session.end(CreationEndReason.disposed);
      expect(sink.events.map((e) => e['type']),
          ['creation_started', 'creation_ended']);
      expect(sink.events.last['reason'], 'savedArtwork');
    });

    test('開いている回があるときに始めると、前の回を閉じる', () {
      final first = CreationSessionLog.start('artwork_1');
      final second = CreationSessionLog.start('artwork_2');
      expect(first.isEnded, isTrue);
      expect(CreationSessionLog.current, same(second));
      expect(sink.events[1]['type'], 'creation_ended');
      expect(sink.events[1]['creationSessionId'], first.id);
      expect(sink.events[1]['reason'], 'closed');
      // 前の回の終わりは前の作品の所に、新しい回の始まりは新しい作品の所に書く
      expect(sink.artworkIds, ['artwork_1', 'artwork_1', 'artwork_2']);
      expect(sink.events[2]['creationSessionId'], second.id);
      expect(sink.events[2]['seq'], 0);
    });

    test('同じ作品を何回かに分けて作ると、同じ作品の所に回ごとの ID で並ぶ', () {
      CreationSessionLog.start('artwork_1', {'startKind': 'new'})
          .end(CreationEndReason.savedDraft, {'draftId': 'd1'});
      final second =
          CreationSessionLog.start('artwork_1', {'startKind': 'draft'});
      second.end(CreationEndReason.savedArtwork);
      expect(sink.artworkIds.toSet(), {'artwork_1'});
      expect(sink.events.map((e) => e['creationSessionId']).toSet().length, 2);
      expect(sink.events.map((e) => e['seq']), [0, 1, 0, 1]);
    });
  });
}
