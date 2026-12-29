import 'operation_log.dart';

/// 制作の回（キャンバスを開いてから閉じるまで）の操作の記録
///
/// 記録は、キャンバスを開く側が渡す作品 ID の所に書く。作品 ID はキャンバスを新しく
/// 始めたときに決め、下書きに保存して何回かに分けて作っても変わらないので、
/// 1 つの作品の制作の回は、すべて同じ所に並ぶ。
/// 始まり（creation_started）から終わり（creation_ended）までの記録に、
/// 回の ID（creationSessionId）と通し番号（seq）を付ける。
/// アプリが終了されたときは終わりの記録が残らない
class CreationSessionLog {
  CreationSessionLog._(this.artworkId, this._startedAt);

  /// 記録を書く作品の ID（作品として保存すると、この ID の作品になる。
  /// 作品にならないこともある）
  final String artworkId;

  /// 回の ID
  final String id = OperationLog.newId();

  final DateTime _startedAt;
  int _seq = 0;
  bool _ended = false;

  /// いま開いている制作の回（キャンバスを開いていないときは null）
  ///
  /// 制作の画面から開くルート提案の画面が、同じ回の中に記録するために使う
  static CreationSessionLog? get current => _current;
  static CreationSessionLog? _current;

  /// 終わったか
  bool get isEnded => _ended;

  /// 作品 [artworkId] の制作の回を始め、始まりを記録する。
  /// 開いている回があれば、先に閉じる（closed）
  static CreationSessionLog start(String artworkId,
      [Map<String, Object?> fields = const {}]) {
    _current?.end(CreationEndReason.closed);
    final session = CreationSessionLog._(artworkId, OperationLog.now());
    _current = session;
    session.log(OperationEvent.creationStarted, fields);
    return session;
  }

  /// 回の中の操作を記録する（終わった後は記録しない）
  void log(String type, [Map<String, Object?> fields = const {}]) {
    if (_ended) return;
    _write(type, fields);
  }

  /// 回を閉じ、終わりを記録する（2 回目からは何もしない）
  void end(String reason, [Map<String, Object?> fields = const {}]) {
    if (_ended) return;
    _write(OperationEvent.creationEnded, {
      ...fields,
      'reason': reason,
      'durationMs': OperationLog.now().difference(_startedAt).inMilliseconds,
    });
    _ended = true;
    if (identical(_current, this)) _current = null;
  }

  /// 回の ID と通し番号を付けて、作品の所に書く
  /// （seq は、端末の時刻が同じ記録の順番を分かるようにするためのもの）
  void _write(String type, Map<String, Object?> fields) {
    OperationLog.log(
        artworkId, type, {...fields, 'creationSessionId': id, 'seq': _seq++});
  }
}

/// 制作の回の終わり方（creation_ended の reason）
abstract final class CreationEndReason {
  /// 作品として保存した
  static const savedArtwork = 'savedArtwork';

  /// 下書きに保存して閉じた
  static const savedDraft = 'savedDraft';

  /// 保存せずに閉じた
  static const closedWithoutSaving = 'closedWithoutSaving';

  /// ルート提案のルートを持って、軌跡の記録に移った
  static const walkRoute = 'walkRoute';

  /// 下書きの一覧から別の下書きを開いた（今のキャンバスは保存されずに閉じる）
  static const openedOtherDraft = 'openedOtherDraft';

  /// 上のどれでもない閉じ方（念のため）
  static const closed = 'closed';

  /// 画面が閉じられた（念のため）
  static const disposed = 'disposed';
}
