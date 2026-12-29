import 'dart:typed_data';
import 'dart:ui';
import 'dart:math' as math;
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:flutter/rendering.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gmaps;
import 'package:intl/intl.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tutorial_coach_mark/tutorial_coach_mark.dart';
import 'artwork.dart';
import 'artwork_home_view.dart';
import 'artwork_store.dart';
import 'canvas_scale_widgets.dart';
import 'creation_tutorial_screen.dart';
import 'draft_list_screen.dart';
import 'draft_store.dart';
import 'operation_log/creation_session_log.dart';
import 'operation_log/operation_log.dart';
import 'polyline_painter.dart';
import 'route_generation_screen.dart';
import 'route_service.dart';
import 'theme/app_colors.dart';
import 'theme/app_spacing.dart';
import 'trajectory.dart';
import 'trajectory_store.dart';

import 'utils/canvas_scale.dart';
import 'utils/trajectory_sort.dart';
import 'utils/trajectory_usage.dart';
import 'utils/display_format.dart';
import 'utils/utils.dart';
import 'widgets/adaptive_dialog_action.dart';
import 'widgets/trajectory_sort_chip.dart';
import 'widgets/upward_draggable.dart';

class ArtworkCreationScreen extends StatefulWidget {
  /// 外部で確定済みのキャンバススケール（スケールバーの距離、メートル）
  ///
  /// 共創プロジェクトのように、スケールがプロジェクト単位で決まっている場合に渡す。
  /// 指定すると制作ホームでのスケール選択を省き、この画面から選び直すこともできない。
  final double? fixedScaleBarDistance;

  /// キャンバスを開いたとき・閉じたときに呼ばれる（開いている間は、下のナビゲーション
  /// バーを隠すため。HomeShell が渡す）
  final ValueChanged<bool>? onCanvasOpenChanged;

  /// ルート提案で「このルートで歩く」が選ばれたときに呼ばれる
  /// （{'routePath': List<LatLng>, 'metadata': Map}。HomeShell が記録のタブに移る）。
  /// 渡されていないときは、この画面を閉じて呼び出し元に返す
  final ValueChanged<Map<String, dynamic>>? onWalkRoute;

  ArtworkCreationScreen({
    this.fixedScaleBarDistance,
    this.onCanvasOpenChanged,
    this.onWalkRoute,
  });

  @override
  _ArtworkCreationScreenState createState() => _ArtworkCreationScreenState();
}

class _ArtworkCreationScreenState extends State<ArtworkCreationScreen>
    with WidgetsBindingObserver {
  List<TransformablePolyline> selectedTrajectories = [];
  TransformablePolyline? selectedItem;
  final GlobalKey _boundaryKey = GlobalKey();

  // コーチマーク用 GlobalKey
  final GlobalKey _trajectoryListKey = GlobalKey();
  final GlobalKey _rightButtonsKey = GlobalKey();
  final GlobalKey _scaleBarKey = GlobalKey();
  final GlobalKey _menuButtonKey = GlobalKey();
  Set<String> temporarilyUsedGroupIds = {}; // キャンバスに配置中の軌跡のgroupId
  String? _currentDraftId; // いま開いている下書きの ID（新規の制作では null）
  // 開いた下書きの下絵がまだ表示できていない（取得中・取得失敗）ときの、その下書き。
  // この間に上書き保存しても、保存済みの下絵を消さないようにする
  Map<String, dynamic>? _unrestoredGuideImageDraft;

  bool isRotating = false;
  bool isScaling = false;
  final double canvasPadding = 20.0;

  // 回転ハンドル用の状態変数
  double? _rotationStartAngle; // ドラッグ開始時の基準角度
  bool _isRotationHandleDragging = false; // 回転ハンドルドラッグ中フラグ

  // 軌跡のサイズ定義
  final double trajectorySize = 100.0;

  /// 制作ホームに、作品の作り方のチュートリアルを勧めるカードを出すか（#189）
  bool _showTutorialCard = false;
  static const String _tutorialCardDismissedKey =
      'creation_tutorial_card_dismissed';

  // キャンバスのスケール（スケールバーが表す距離、メートル）
  // 制作の開始時に決め、制作中は変更しない（#132）
  double _scaleBarDistanceMeters = CanvasScale.defaultDistance;
  bool _scaleDecided = false; // false の間は制作ホーム（スケール選択と下書き一覧）を表示する
  List<Map<String, dynamic>>? _drafts; // 制作ホームに並べる下書き（読み込み中は null）
  bool _isLeavingCanvas = false; // 「戻る」の確認ダイアログを二重に出さないためのフラグ
  final Map<String, double> _trajectoryExtentCache = {}; // groupId → 差し渡し(m)

  // ガイド画像機能用の状態変数
  File? _guideImage;
  double _guideImageOpacity = 0.5;
  bool _showGuideImagePanel = false; // 下絵の設定のパネル（右上のボタンの下）の表示・非表示
  bool _guideImageVisible = true; // ガイド画像の表示・非表示
  Offset _guideImagePosition = Offset.zero; // ガイド画像の位置
  double _guideImageScale = 1.0; // ガイド画像のスケール
  double _guideImageLastScale = 1.0; // スケール操作用
  bool _guideImageLocked = false; // ガイド画像の位置・サイズ固定
  bool _showLayerPanel = false;

  // ルート提案用スケッチモード（キャンバス上で歩きたい形をなぞる）
  bool _isRouteSketchMode = false;
  List<List<Offset>> _routeSketchStrokes = [];
  bool _isLocatingForRoute = false; // 現在地取得中

  // 軌跡リスト用のデータ（画面下部に常時表示）
  // 手持ちの軌跡（アプリで記録したもの + 取り込んだもの）。新しい順
  List<Trajectory> _trajectories = [];
  // 完成作品に使われている軌跡（作品の strokes から求める）
  Set<String> _artworkUsedGroupIds = {};
  // 下書き（いま開いているものを除く）に使われている軌跡。下書きの中身から求める
  Set<String> _draftUsedGroupIds = {};
  bool _isTrajectoryListLoading = true;

  // 軌跡リストの並び順（#64）。制作のタブは残るので、アプリを開いている間は残る
  TrajectorySortOrder _sortOrder = TrajectorySortOrder.newest;
  // 近い順の基準にする現在地（近い順を選んだときにだけ取る）
  Position? _sortOrigin;
  // 現在地から軌跡までの距離（m）。軌跡の ID → 距離。現在地を取り直したら消す
  final Map<String, double> _distanceFromSortOriginCache = {};
  bool _isLocatingForSort = false; // 近い順のための現在地を取得中
  final ScrollController _trajectoryListScrollController = ScrollController();

  // 操作の記録（運用評価で制作の過程を分析するために残す）。
  // キャンバスを開いてから閉じるまでの制作の回（開いていないときは null）
  CreationSessionLog? _creationLog;
  // 作品 ID。キャンバスを新しく始めたときに決め、下書きに保存すると下書きに書き、
  // 下書きを開くと引き継ぐ。作品として保存すると、この ID の作品になる
  // （操作の記録は、この ID の作品の所に書き、制作の過程を作品ごとにまとめる）
  String? _artworkId;
  // 最後に保存した下書きの ID（_saveDraft が決める。制作の回の終わりの記録に入れる）
  String? _lastSavedDraftId;
  // 動かし始め・回し始めたときの値（指を離したときに、前と後を 1 回だけ記録する）
  Offset? _moveStartPosition;
  double? _rotationStartValue;
  (Offset, double)? _guideImageMoveStart; // 下絵の位置と大きさ
  double? _guideImageOpacityStart;
  // 制作の途中でアプリを離れたことを記録したか（戻ったときの記録と組にする）
  bool _loggedAppPaused = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadTrajectories();

    final fixedScale = widget.fixedScaleBarDistance;
    if (fixedScale != null && fixedScale > 0) {
      _scaleBarDistanceMeters = fixedScale;
      _scaleDecided = true;
      _showCoachMarkAfterLayout();
      _startCreationSessionAfterLayout(startKind: 'new');
    }
    // 下書きに使われている軌跡を軌跡リストから外すため、スケールが固定の場合も読み込む
    _reloadDrafts();
    _loadTutorialCard();
  }

  /// チュートリアルを勧めるカードを、まだ閉じていなければ出す
  Future<void> _loadTutorialCard() async {
    final prefs = await SharedPreferences.getInstance();
    final dismissed = prefs.getBool(_tutorialCardDismissedKey) ?? false;
    if (!mounted || dismissed) return;
    setState(() => _showTutorialCard = true);
  }

  /// カードを閉じる（次からは出さない。チュートリアルは右上の？からいつでも開ける）
  Future<void> _dismissTutorialCard() async {
    setState(() => _showTutorialCard = false);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_tutorialCardDismissedKey, true);
  }

  /// 作品の作り方のチュートリアルを開く（練習用の軌跡は、この画面の外に出ない）
  void _openTutorial() {
    if (_showTutorialCard) _dismissTutorialCard();
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const CreationTutorialScreen()),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _endCreationSession(CreationEndReason.disposed);
    _trajectoryListScrollController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 操作の記録: 制作の途中でアプリを離れた・戻った（キャンバスを開いているときだけ）
    if (_creationLog == null) return;
    if (state == AppLifecycleState.paused && !_loggedAppPaused) {
      _loggedAppPaused = true;
      _logCreation(OperationEvent.appPaused);
    } else if (state == AppLifecycleState.resumed && _loggedAppPaused) {
      _loggedAppPaused = false;
      _logCreation(OperationEvent.appResumed);
    }
  }

  // ─── 操作の記録（運用評価の分析に使う。位置はキャンバスの上の座標） ───

  /// 操作の記録に入れる、キャンバスの上の軌跡 1 本
  ///
  /// x・y は軌跡の中心のキャンバスの上の座標（px）、rotation はラジアン
  Map<String, Object?> _strokeLogFields(TransformablePolyline item) => {
        'trajectoryId': item.groupId,
        'x': item.position.dx,
        'y': item.position.dy,
        'rotation': item.rotation,
        'scale': item.scale,
        'placedAt': item.placedAt?.millisecondsSinceEpoch,
      };

  /// キャンバスの上の軌跡すべて（重なり順。0 がいちばん下）
  List<Map<String, Object?>> _strokeSnapshot() =>
      [for (final item in selectedTrajectories) _strokeLogFields(item)];

  /// 制作の回の中の操作を記録する（キャンバスを開いていないときは記録しない）
  void _logCreation(String type, [Map<String, Object?> fields = const {}]) {
    _creationLog?.log(type, fields);
  }

  /// キャンバスが描かれてから、制作の回を始める（キャンバスの大きさを記録に入れるため）
  ///
  /// [startKind] は 'new'（新しく始めた）か 'draft'（下書きから再開した）。
  /// [artworkId] は下書きに入っていた作品 ID（新しく始めたときと、この版より前に
  /// 保存した下書きで ID が無いときは、ここで決める）
  void _startCreationSessionAfterLayout({
    required String startKind,
    String? draftId,
    String? artworkId,
    bool hasGuideImage = false,
  }) {
    // 下書き・作品の保存に使うので、回を始める前（キャンバスが描かれる前）に決める
    final id = artworkId ?? ArtworkStore.newArtworkId();
    _artworkId = id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scaleDecided) return;
      final canvasSize = _boundaryKey.currentContext?.size;
      _creationLog = CreationSessionLog.start(id, {
        'startKind': startKind,
        'draftId': draftId,
        'scaleBarDistanceM': _scaleBarDistanceMeters,
        'canvasWidth': canvasSize?.width,
        'canvasHeight': canvasSize?.height,
        'strokeCount': selectedTrajectories.length,
        'strokes': _strokeSnapshot(),
        'hasGuideImage': hasGuideImage || _guideImage != null,
        'availableTrajectoryCount':
            _isTrajectoryListLoading ? null : _availableTrajectories().length,
        'sortOrder': _sortOrder.name,
      });
    });
  }

  /// 制作の回を閉じ、終わりを記録する（回を開いていないときは何もしない）
  ///
  /// [strokes] は閉じる前のキャンバスの上の軌跡。下書きに保存するとキャンバスが
  /// 空になるため、保存の前に取ったものを渡す（渡さなければ今のキャンバスから取る）
  void _endCreationSession(
    String reason, {
    Map<String, Object?> fields = const {},
    List<Map<String, Object?>>? strokes,
  }) {
    final log = _creationLog;
    if (log == null) return;
    _creationLog = null;
    _loggedAppPaused = false;
    final snapshot = strokes ?? _strokeSnapshot();
    log.end(reason, {
      ...fields,
      'strokeCount': snapshot.length,
      'strokes': snapshot,
    });
  }

  /// 重なり順が変わったときに記録する（[fromIndex] は変わる前の位置。0 がいちばん下）。
  /// [cause] は 'tapCanvas'・'tapLayerPanel'・'dragLayerPanel'。変わらなければ残さない
  void _logLayerOrderChange(
      TransformablePolyline item, int fromIndex, String cause) {
    final toIndex = selectedTrajectories.indexOf(item);
    if (toIndex < 0 || toIndex == fromIndex) return;
    _logCreation(OperationEvent.layerOrderChanged, {
      'trajectoryId': item.groupId,
      'fromIndex': fromIndex,
      'toIndex': toIndex,
      'cause': cause,
    });
  }

  /// 軌跡を動かし終えたときに記録する（動いていなければ残さない）
  void _logStrokeMoved(TransformablePolyline item) {
    final from = _moveStartPosition;
    _moveStartPosition = null;
    if (from == null || (item.position - from).distance < 0.5) return;
    _logCreation(OperationEvent.strokeMoved, {
      'trajectoryId': item.groupId,
      'fromX': from.dx,
      'fromY': from.dy,
      'toX': item.position.dx,
      'toY': item.position.dy,
      'layerIndex': selectedTrajectories.indexOf(item),
    });
  }

  /// 軌跡を回し終えたときに記録する（回っていなければ残さない）
  void _logStrokeRotated(TransformablePolyline item) {
    final from = _rotationStartValue;
    _rotationStartValue = null;
    if (from == null || item.rotation == from) return;
    _logCreation(OperationEvent.strokeRotated, {
      'trajectoryId': item.groupId,
      'fromRotation': from,
      'toRotation': item.rotation,
      'layerIndex': selectedTrajectories.indexOf(item),
    });
  }

  /// 下絵を動かし終えたときに記録する（位置も大きさも変わっていなければ残さない）
  void _logGuideImageMoved() {
    final start = _guideImageMoveStart;
    _guideImageMoveStart = null;
    if (start == null) return;
    final (fromPosition, fromScale) = start;
    if ((_guideImagePosition - fromPosition).distance < 0.5 &&
        (_guideImageScale - fromScale).abs() < 0.001) {
      return;
    }
    _logCreation(OperationEvent.guideImageMoved, {
      'fromX': fromPosition.dx,
      'fromY': fromPosition.dy,
      'fromScale': fromScale,
      'toX': _guideImagePosition.dx,
      'toY': _guideImagePosition.dy,
      'toScale': _guideImageScale,
    });
  }

  /// 下絵の不透明度を変え終えたときに記録する（変わっていなければ残さない）
  void _logGuideImageOpacityChanged() {
    final from = _guideImageOpacityStart;
    _guideImageOpacityStart = null;
    if (from == null || from == _guideImageOpacity) return;
    _logCreation(OperationEvent.guideImageOpacityChanged,
        {'from': from, 'to': _guideImageOpacity});
  }

  /// 制作ホームに並べる下書きを読み込む
  Future<void> _reloadDrafts() async {
    List<Map<String, dynamic>> drafts;
    try {
      drafts = DraftStore.newestFirst(await DraftStore.loadAll());
    } catch (e) {
      print("下書きの読み込みエラー: $e");
      drafts = [];
    }
    if (!mounted) return;
    setState(() {
      _drafts = drafts;
    });
    _refreshDraftUsage();
  }

  /// 軌跡の ID → 軌跡（下書きを開くときに、ストロークの座標を引く）
  Map<String, Trajectory> get _trajectoriesById =>
      {for (final trajectory in _trajectories) trajectory.id: trajectory};

  /// 下書きに使われている軌跡を求め直す
  ///
  /// 軌跡の使用は一度きりのため、下書きに使った軌跡は軌跡リストに出さない。
  /// 使用済みの記録は持たず、いま存在する下書きの strokes から毎回求めるので、
  /// 下書きを削除したり、下書きから軌跡を外して保存し直したりすれば、
  /// その軌跡は自動的に軌跡リストへ戻る。
  /// 開いている下書きの軌跡は、キャンバス上の配置（一時使用中）として扱う
  void _refreshDraftUsage() {
    final drafts = _drafts;
    if (!mounted || drafts == null) return;

    final used = TrajectoryUsage.usedTrajectoryIds([
      for (final draft in drafts)
        if (draft['draftId'] != _currentDraftId)
          Stroke.listFrom(draft['strokes']),
    ]);
    setState(() {
      _draftUsedGroupIds = used;
    });
  }

  /// キャンバス上の軌跡が参照する軌跡の ID
  ///
  /// 軌跡リストから置いた軌跡は ID を持っている。持っていない・保存されていない
  /// 場合（通常は起きない）は、座標から ID を作って軌跡を保存し、参照できるようにする
  Future<String> _trajectoryIdOf(TransformablePolyline item) async {
    final id = item.groupId ?? generateGroupId(item.polyline);
    item.groupId = id;
    if (await TrajectoryStore.get(id) == null) {
      await TrajectoryStore.add(Trajectory(
        id: id,
        source: TrajectorySource.gps,
        points: item.polyline,
        distanceKm: trajectoryLengthKm(item.polyline),
        steps: 0,
      ));
    }
    return id;
  }

  /// 制作ホームで下書きを削除する
  Future<void> _deleteDraftFromHome(Map<String, dynamic> draft) async {
    final draftId = draft['draftId'] as String?;
    if (draftId == null) return;
    try {
      await DraftStore.delete(draftId);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('下書きを削除できませんでした。もう一度お試しください。')),
      );
      return;
    }
    // 操作の記録: 消した下書きの作品の所に残す（この版より前に保存した下書きには
    // 作品 ID が無いため、残さない）
    final draftArtworkId = draft['artworkId'];
    if (draftArtworkId is String) {
      OperationLog.log(draftArtworkId, OperationEvent.draftDeleted,
          {'draftId': draftId, 'from': 'home'});
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('下書きを削除しました')),
    );
    await _reloadDrafts();
  }

  /// キャンバスを空にして制作ホームに戻る
  ///
  /// [keepGuideImage] が true の場合は下絵を残す（同じ下絵でスケールだけ選び直すとき）
  void _returnToHome({bool keepGuideImage = false}) {
    // 制作の回は、閉じ方が分かるところで先に閉じている（ここは念のため）
    _endCreationSession(CreationEndReason.closed);
    setState(() {
      selectedTrajectories.clear();
      selectedItem = null;
      temporarilyUsedGroupIds.clear();
      // 読み込んでいた下書きを上書きしないよう、次は新規の制作として扱う
      _currentDraftId = null;
      _unrestoredGuideImageDraft = null;
      _showLayerPanel = false;
      _isRouteSketchMode = false;
      _routeSketchStrokes = [];
      if (!keepGuideImage) {
        _guideImage = null;
        _guideImageOpacity = 0.5;
        _guideImagePosition = Offset.zero;
        _guideImageScale = 1.0;
        _guideImageLastScale = 1.0;
        _guideImageLocked = false;
        _guideImageVisible = true;
        _showGuideImagePanel = false;
      }
      _scaleDecided = false;
    });
    // 開いていた下書きの軌跡が一瞬リストに戻らないよう、手元の一覧ですぐ求め直す
    _refreshDraftUsage();
    _reloadDrafts();
  }

  /// キャンバスが表示されてからコーチマークを出す
  ///
  /// コーチマークはキャンバス上の部品を指すため、スケールが決まってから表示する
  void _showCoachMarkAfterLayout() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showArtworkCoachMarkIfNeeded();
    });
  }

  Future<void> _showArtworkCoachMarkIfNeeded() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('coach_mark_artwork_shown') ?? false) return;
    if (!mounted) return;

    void markShown() {
      prefs.setBool('coach_mark_artwork_shown', true);
    }

    // コーチマークは画面を暗く覆い、その上に文字を出す（テーマの inverse の色の組）
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    Widget coachMarkText(String title, String body) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title,
                style: textTheme.titleLarge
                    ?.copyWith(color: colorScheme.onInverseSurface)),
            const SizedBox(height: AppSpacing.sm),
            Text(body,
                style: textTheme.bodyMedium
                    ?.copyWith(color: colorScheme.onInverseSurface)),
          ],
        );

    final targets = [
      TargetFocus(
        identify: 'trajectory_list',
        keyTarget: _trajectoryListKey,
        shape: ShapeLightFocus.RRect,
        radius: 12,
        paddingFocus: 8,
        enableOverlayTab: true,
        contents: [
          TargetContent(
            align: ContentAlign.top,
            child: coachMarkText(
                '軌跡リスト',
                '上へドラッグしてキャンバスに置こう。タップで記録した場所を確認できます\n'
                    '1 つの軌跡は 1 つの作品にだけ使えます'),
          ),
        ],
      ),
      TargetFocus(
        identify: 'right_buttons',
        keyTarget: _rightButtonsKey,
        shape: ShapeLightFocus.RRect,
        radius: 12,
        paddingFocus: 8,
        enableOverlayTab: true,
        contents: [
          TargetContent(
            align: ContentAlign.bottom,
            child: coachMarkText('ツールボタン', '下絵の設定、ルート提案、レイヤーの確認ができます'),
          ),
        ],
      ),
      TargetFocus(
        identify: 'scale_bar',
        keyTarget: _scaleBarKey,
        shape: ShapeLightFocus.RRect,
        radius: 12,
        paddingFocus: 8,
        enableOverlayTab: true,
        contents: [
          TargetContent(
            align: ContentAlign.bottom,
            child: coachMarkText('スケールバー', 'このキャンバスの縮尺です。軌跡はこの縮尺の大きさで配置されます。\n制作を始めるときに決め、制作中は変更できません'),
          ),
        ],
      ),
      TargetFocus(
        identify: 'menu_button',
        keyTarget: _menuButtonKey,
        shape: ShapeLightFocus.RRect,
        radius: 12,
        paddingFocus: 8,
        enableOverlayTab: true,
        contents: [
          TargetContent(
            align: ContentAlign.bottom,
            child: coachMarkText('メニュー', '作品の保存や下書き保存はここから'),
          ),
        ],
      ),
    ];

    TutorialCoachMark(
      targets: targets,
      colorShadow: colorScheme.inverseSurface,
      textSkip: 'スキップ',
      paddingFocus: 10,
      opacityShadow: 0.8,
      onFinish: markShown,
      onSkip: () {
        markShown();
        return true;
      },
    ).show(context: context);
  }

  /// 軌跡リストに出す手持ちの軌跡と、完成作品に使われている軌跡を読み込む
  ///
  /// どちらも起動時にサーバーから読み込んだもの（TrajectoryStore・ArtworkStore）を使い、
  /// サーバーには問い合わせない
  Future<void> _loadTrajectories() async {
    try {
      final trajectories = await TrajectoryStore.loadAll();
      final artworkUsedGroupIds = TrajectoryUsage.usedTrajectoryIds(
          (await ArtworkStore.loadAll()).map((artwork) => artwork.strokes));

      print("📊 軌跡リスト用データ読み込み完了: 軌跡 ${trajectories.length}件, "
          "作品に使用済み ${artworkUsedGroupIds.length}件");

      if (!mounted) return;
      setState(() {
        _trajectories = trajectories;
        _artworkUsedGroupIds = artworkUsedGroupIds;
        _isTrajectoryListLoading = false;
      });
      _refreshDraftUsage();
    } catch (e) {
      print("❌ 軌跡の読み込みエラー: $e");
      // 読み込みに失敗しても制作ホームへ進めるようにする
      if (!mounted) return;
      setState(() {
        _isTrajectoryListLoading = false;
      });
    }
  }

  /// ガイド画像を選択するメソッド
  Future<void> _pickGuideImage() async {
    try {
      final ImagePicker picker = ImagePicker();
      // 下絵は下書きとともに Firestore に保存するため、大きすぎない JPEG で受け取る
      // （HEIC などの写真も JPEG に変換される）
      final XFile? image = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 2048,
        maxHeight: 2048,
        imageQuality: 90,
      );

      if (!mounted) return;

      if (image != null) {
        final replaced = _guideImage != null;
        setState(() {
          _guideImage = File(image.path);
          _showGuideImagePanel = true;
        });
        _logCreation(OperationEvent.guideImageSet, {'replaced': replaced});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('下絵を設定しました')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('画像を選べませんでした。もう一度お試しください。')),
      );
    }
  }

  /// ガイド画像の表示・非表示を切り替えるメソッド
  void _toggleGuideImageVisibility() {
    setState(() {
      _guideImageVisible = !_guideImageVisible;
    });
    _logCreation(OperationEvent.guideImageVisibilityChanged,
        {'visible': _guideImageVisible});
  }

  // 作品を保存する
  Future<void> _saveArtwork() async {
    final artworkName = await _promptForArtworkName(); // 作品名を入力

    // キャンセルしたときは何もしない
    if (!mounted || artworkName == null) return;

    if (artworkName.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('作品名を入力してください。')),
      );
      return;
    }

    // 作品名を入力したキーボードが閉じきってから、撮影・計測する
    await _waitForKeyboardToClose();
    if (!mounted) return;

    // ローディングインジケーターを表示
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(
        child: CircularProgressIndicator.adaptive(),
      ),
    );

    try {
      // 選択状態の軌跡があれば解除する（保存画像に選択枠が表示されないように）
      if (selectedItem != null) {
        setState(() {
          selectedItem = null;
        });
        await Future.delayed(const Duration(milliseconds: 50));
      }

      // ガイド画像が表示されている場合は一時的に非表示にする
      final bool wasGuideImageVisible = _guideImageVisible;
      if (_guideImage != null && _guideImageVisible) {
        setState(() {
          _guideImageVisible = false;
        });
        // UIの更新を待つ
        await Future.delayed(const Duration(milliseconds: 100));
      }

      RenderRepaintBoundary boundary = _boundaryKey.currentContext!
          .findRenderObject() as RenderRepaintBoundary;
      var image = await boundary.toImage();
      ByteData? byteData = await image.toByteData(format: ImageByteFormat.png);
      Uint8List pngBytes = byteData!.buffer.asUint8List();

      // ガイド画像の表示状態を復元
      if (_guideImage != null && wasGuideImageVisible) {
        setState(() {
          _guideImageVisible = true;
        });
      }

      // 作品 ID は、キャンバスを始めたときに決めたもの（操作の記録を書く所と同じ ID）。
      // 作品にした下書きが消せずに残り、そこからもう一度保存したときなど、
      // 同じ ID の作品がすでにあれば、上書きしないよう新しく決める
      // （記録はそのまま制作中の作品 ID の所に書き、artwork_saved に保存した ID を入れる）
      final creationArtworkId = _artworkId ?? ArtworkStore.newArtworkId();
      final artworkId = await ArtworkStore.get(creationArtworkId) == null
          ? creationArtworkId
          : ArtworkStore.newArtworkId();

      // キャンバスのサイズを取得
      final canvasSize = _boundaryKey.currentContext!.size!;

      if (!mounted) return;

      // 実際のスクリーンサイズ（AppBarを除く）を取得
      // （作品詳細画面は、この大きさを基準にストロークの位置を合わせる）
      final mediaQuery = MediaQuery.of(context);
      final screenHeight = mediaQuery.size.height -
          mediaQuery.padding.top -
          mediaQuery.padding.bottom -
          AppBar().preferredSize.height;
      final screenWidth = mediaQuery.size.width;

      print('保存時のキャンバスサイズ: ${canvasSize.width} x ${canvasSize.height}');
      print('保存時の実際の画面サイズ: $screenWidth x $screenHeight');

      // ストローク（軌跡への参照）と、総距離・総歩数
      final strokes = <Stroke>[];
      double totalDistance = 0.0;
      int totalSteps = 0;
      for (final item in selectedTrajectories) {
        final trajectoryId = await _trajectoryIdOf(item);
        final trajectory = await TrajectoryStore.get(trajectoryId);
        totalDistance += trajectory?.distanceKm ?? 0.0;
        totalSteps += trajectory?.steps ?? 0;
        strokes.add(Stroke(
          trajectoryId: trajectoryId,
          x: item.position.dx,
          y: item.position.dy,
          scale: item.scale,
          rotation: item.rotation,
          placedAt: item.placedAt,
        ));
        print('軌跡 $trajectoryId: 位置 (${item.position.dx}, ${item.position.dy}), '
            '回転 ${item.rotation}, スケール ${item.scale}');
      }

      // 下絵を使っていれば、画像と置き方も作品に残す（作品の詳細で重ねて見られるように。#63）。
      // 置き方は、下絵を描いているキャンバスの枠（canvasSize）の中での値
      final guideImageFile = _guideImage;
      final guideImage = guideImageFile == null
          ? null
          : GuideImagePlacement(
              x: _guideImagePosition.dx,
              y: _guideImagePosition.dy,
              scale: _guideImageScale,
              opacity: _guideImageOpacity,
              boxWidth: canvasSize.width,
              boxHeight: canvasSize.height,
            );

      final now = DateTime.now();
      final artwork = Artwork(
        id: artworkId,
        name: artworkName,
        createdAt: now,
        updatedAt: now,
        canvasWidth: screenWidth,
        canvasHeight: screenHeight,
        scaleBarDistance: _scaleBarDistanceMeters,
        strokes: strokes,
        totalDistanceKm: totalDistance,
        totalSteps: totalSteps,
        guideImage: guideImage,
      );
      final guideImageError = await ArtworkStore.save(artwork, pngBytes,
          guideImageFile: guideImageFile);

      // 操作の記録: 作品として保存し、制作の回を閉じる
      _logCreation(OperationEvent.artworkSaved, {
        // 保存した作品の ID（ふつうは記録を書いている作品の ID と同じ）
        'artworkId': artworkId,
        'fromDraftId': _currentDraftId,
        'strokeCount': strokes.length,
        'strokes': _strokeSnapshot(),
        'hasGuideImage': guideImageFile != null,
        'guideImageSaved':
            guideImageFile == null ? null : guideImageError == null,
      });
      _endCreationSession(CreationEndReason.savedArtwork);

      // 作品に使った軌跡は、作品の strokes から使用済みと判定される
      temporarilyUsedGroupIds.clear();

      // 作品になった下書きを削除する（失敗しても作品の保存は成功として扱う）
      final completedDraftId = _currentDraftId;
      if (completedDraftId != null) {
        try {
          await DraftStore.delete(completedDraftId);
        } catch (e) {
          print("❌ 作品にした下書きの削除エラー: $e");
        }
        _currentDraftId = null;
      }

      // ローディングを閉じる
      if (mounted) {
        Navigator.pop(context);
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(guideImageError == null
                ? '作品を保存しました'
                : '作品を保存しました（下絵は保存できませんでした）'),
          ),
        );
        // 制作のホームに戻る（作品に使った軌跡は、軌跡リストから外れる）
        _returnToHome();
        _loadTrajectories();
      }
    } catch (e) {
      // ローディングを閉じる
      if (mounted) {
        Navigator.pop(context);
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('作品を保存できませんでした。もう一度お試しください。')),
        );
      }
    }
  }

  // 作品名を入力するダイアログを表示
  /// 画面のキーボードが閉じきるのを待つ（長くても 1 秒で打ち切る）
  ///
  /// 作品名の入力直後はキーボードが閉じる途中で、キャンバスが縮み、画面下部の余白も
  /// 0 になっている。この間に撮影・計測すると、作品画像の下が切れ、キャンバスの
  /// 大きさも違う値で保存される（作品詳細でストロークの位置がずれる）
  Future<void> _waitForKeyboardToClose() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final deadline = DateTime.now().add(const Duration(seconds: 1));
    // キーボードの高さは画面全体（View）から読む。この画面は下のバーを持つ画面
    // （HomeShell）の Scaffold の中にあり、MediaQuery からはキーボードの高さが
    // 取り除かれていて、いつも 0 になるため（それで待たずに撮影していた）
    while (mounted &&
        View.of(context).viewInsets.bottom > 0 &&
        DateTime.now().isBefore(deadline)) {
      await Future.delayed(const Duration(milliseconds: 50));
    }
    // キャンバスが元の大きさに戻った後の描画を待つ
    await WidgetsBinding.instance.endOfFrame;
  }

  /// 作品名を入力してもらう（キャンセルしたときは null）
  ///
  /// 入力欄があるため、iOS でも Material のダイアログにする
  Future<String?> _promptForArtworkName() async {
    String artworkName = '';
    return showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('作品名を入力'),
          content: TextField(
            onChanged: (value) {
              artworkName = value;
            },
            autofocus: true,
            decoration: const InputDecoration(labelText: '作品名'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('キャンセル'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, artworkName.trim()),
              child: const Text('保存'),
            ),
          ],
        );
      },
    );
  }

  // 選択された軌跡を削除する
  void _removeSelectedTrajectory() {
    if (selectedItem != null) {
      // 操作の記録: 外す直前の位置と回転
      _logCreation(OperationEvent.strokeRemoved, {
        ..._strokeLogFields(selectedItem!),
        'layerIndex': selectedTrajectories.indexOf(selectedItem!),
      });
      setState(() {
        selectedTrajectories.remove(selectedItem);

        // 保存されたgroupIdを使用して一時使用中リストから削除
        if (selectedItem!.groupId != null) {
          print("🗑️ 軌跡を削除: groupId=${selectedItem!.groupId}");

          // 配置中の軌跡から外す（軌跡リストに戻る）
          if (temporarilyUsedGroupIds.contains(selectedItem!.groupId)) {
            temporarilyUsedGroupIds.remove(selectedItem!.groupId);
            print("✅ temporarilyUsedGroupIdsから削除しました");
          }
        }

        selectedItem = null;
      });
    }
  }

  // 作品の途中保存（保存できたら true）
  //
  // [draftId] を指定した場合はその下書きを上書きし、null の場合は新しい下書きを作る。
  // 下書きは Firestore に保存するため、アプリを再インストールしても復元できる
  Future<bool> _saveDraft({String? draftId}) async {
    _lastSavedDraftId = null;
    try {
      final canvasSize = _boundaryKey.currentContext!.size!;
      // 軌跡は参照（軌跡の ID）で持ち、位置はキャンバス上の px で持つ
      final strokes = <Map<String, dynamic>>[];
      for (final item in selectedTrajectories) {
        strokes.add(Stroke(
          trajectoryId: await _trajectoryIdOf(item),
          x: item.position.dx,
          y: item.position.dy,
          scale: item.scale,
          rotation: item.rotation,
          placedAt: item.placedAt,
        ).toMap());
      }
      final draftState = <String, dynamic>{
        'canvasWidth': canvasSize.width,
        'canvasHeight': canvasSize.height,
        'scaleBarDistance': _scaleBarDistanceMeters,
        'strokes': strokes,
        'updatedAt': Timestamp.now(),
        // 作品にしたときの作品 ID（開き直して作り続けても、同じ作品の所に記録を書く）
        if (_artworkId != null) 'artworkId': _artworkId,
      };

      // ガイド画像の表示状態を保存（画像そのものは DraftStore.save が保存する）
      if (_guideImage != null) {
        draftState['guideImageOpacity'] = _guideImageOpacity;
        draftState['guideImagePositionDx'] = _guideImagePosition.dx;
        draftState['guideImagePositionDy'] = _guideImagePosition.dy;
        draftState['guideImageScale'] = _guideImageScale;
        draftState['guideImageLocked'] = _guideImageLocked;
      }

      // 下絵をまだ表示できていない下書きを上書きする場合は、保存済みの下絵を残す
      final unrestored = _unrestoredGuideImageDraft;
      final keepStoredGuideImage = _guideImage == null &&
          draftId != null &&
          unrestored?['draftId'] == draftId;
      if (keepStoredGuideImage) {
        for (final key in const [
          'guideImageOpacity',
          'guideImagePositionDx',
          'guideImagePositionDy',
          'guideImageScale',
          'guideImageLocked',
        ]) {
          if (unrestored!.containsKey(key)) draftState[key] = unrestored[key];
        }
      }

      final savedDraft = await DraftStore.save(
        draftState,
        draftId: draftId,
        guideImage: _guideImage,
        keepStoredGuideImage: keepStoredGuideImage,
      );

      // 操作の記録: 下書きに保存した（保存した後、キャンバスは空になる）
      _lastSavedDraftId = savedDraft['draftId'] as String?;
      final hasGuideImage = _guideImage != null || keepStoredGuideImage;
      _logCreation(OperationEvent.draftSaved, {
        'draftId': _lastSavedDraftId,
        'overwrote': draftId != null,
        'strokeCount': strokes.length,
        'strokes': _strokeSnapshot(),
        'hasGuideImage': hasGuideImage,
        'guideImageSaved': _guideImage == null
            ? null
            : savedDraft['guideImageError'] == null,
      });

      // 保存した下書きを手元の一覧にも反映する。下書きに使った軌跡は、この一覧の
      // 中身から「使用中」と判定する（_refreshDraftUsage）。使用済みの表には書き込まない
      final drafts = DraftStore.newestFirst([
        savedDraft,
        ...?_drafts
            ?.where((draft) => draft['draftId'] != savedDraft['draftId']),
      ]);

      if (!mounted) return true;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(savedDraft['guideImageError'] == null
              ? '下書きを保存しました'
              : '下書きを保存しました。ただし、下絵は保存できませんでした。'),
        ),
      );

      // キャンバスの状態をリセット
      setState(() {
        selectedTrajectories.clear();
        temporarilyUsedGroupIds.clear();
        selectedItem = null;
        _drafts = drafts;
      });
      return true;
    } catch (e) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('下書きを保存できませんでした。もう一度お試しください。')),
      );
      return false;
    }
  }

  /// メニューからの下書き保存: 保存できたら制作ホームに戻り、保存した下書きを一覧に出す
  Future<void> _saveDraftAndReturnToHome() async {
    final strokes = _strokeSnapshot();
    final saved = await _saveDraft(draftId: _currentDraftId);
    if (!saved || !mounted) return;
    _endCreationSession(CreationEndReason.savedDraft,
        fields: {'trigger': 'menu', 'draftId': _lastSavedDraftId},
        strokes: strokes);
    // スケールがあらかじめ決められている場合はホームを経由しない
    if (widget.fixedScaleBarDistance == null) {
      _returnToHome();
    } else {
      _startCreationSessionAfterLayout(startKind: 'new');
    }
  }

  // 途中保存した作品を読み込む
  void _loadDraft(Map<String, dynamic> draftData) {
    final canvasWidth = draftData['canvasWidth'];
    final canvasHeight = draftData['canvasHeight'];

    // 壊れていて読めなかった下書きは開かない
    if (draftData['strokes'] is! List ||
        canvasWidth is! num ||
        canvasHeight is! num) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('この下書きは読み込めませんでした')),
      );
      return;
    }

    // 下書きは保存時のスケールで固定して再開する
    // （scaleBarDistance を持たない古い下書きは、当時の初期値として扱う）
    final draftScale = (draftData['scaleBarDistance'] as num?)?.toDouble() ??
        CanvasScale.defaultDistance;

    final fixedScale = widget.fixedScaleBarDistance;
    if (fixedScale != null && draftScale != fixedScale) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              'この下書きはスケールが異なるため開けません（下書き: ${CanvasScale.format(draftScale)}）'),
        ),
      );
      return;
    }

    final wasChoosingScale = !_scaleDecided;
    // ストロークが参照する軌跡の座標を引く（見つからない軌跡は置けない）
    final trajectoriesById = _trajectoriesById;
    final strokes = Stroke.listFrom(draftData['strokes']);
    final missingCount = strokes
        .where((stroke) => !trajectoriesById.containsKey(stroke.trajectoryId))
        .length;

    // 操作の記録: キャンバスを開いているときは、今の制作の回を閉じてから開く
    _endCreationSession(CreationEndReason.openedOtherDraft,
        fields: {'nextDraftId': draftData['draftId']});

    setState(() {
      _scaleBarDistanceMeters = draftScale;
      _scaleDecided = true;

      selectedTrajectories = [
        for (final stroke in strokes)
          if (trajectoriesById[stroke.trajectoryId] case final trajectory?)
            TransformablePolyline(
              trajectory.points,
              Offset(stroke.x, stroke.y),
              groupId: trajectory.id,
              placedAt: stroke.placedAt,
            )
              ..rotation = stroke.rotation
              ..scale = stroke.scale,
      ];

      // 上書き保存できるよう、開いた下書きの ID を覚えておく
      _currentDraftId = draftData['draftId'] as String?;

      // リストに表示されないように一時的に使用中としてマーク
      // （作品として保存するときも、この groupId が使用済みとして記録される）
      temporarilyUsedGroupIds
        ..clear()
        ..addAll(selectedTrajectories
            .map((trajectory) => trajectory.groupId)
            .whereType<String>());

      // ガイド画像は _restoreGuideImage で読み込めてから表示する
      _guideImage = null;
      _showGuideImagePanel = false;
      _unrestoredGuideImageDraft =
          draftData['hasGuideImage'] == true ? draftData : null;
    });

    // 開いた下書きの軌跡はキャンバス上の配置として扱うので、求め直す
    _refreshDraftUsage();

    final draftArtworkId = draftData['artworkId'];
    _startCreationSessionAfterLayout(
      startKind: 'draft',
      draftId: _currentDraftId,
      artworkId: draftArtworkId is String ? draftArtworkId : null,
      hasGuideImage: draftData['hasGuideImage'] == true,
    );

    if (missingCount > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('軌跡が見つからないため、$missingCount本を置けませんでした')),
      );
    }

    if (wasChoosingScale) _showCoachMarkAfterLayout();

    _restoreGuideImage(draftData);
  }

  /// 下書きの下絵を読み込んで表示する
  ///
  /// 端末内にない場合（再インストール後など）は Firestore から取得するため、非同期で行う
  Future<void> _restoreGuideImage(Map<String, dynamic> draftData) async {
    final hasGuideImage = draftData['hasGuideImage'] == true ||
        draftData['guideImagePath'] != null;
    if (!hasGuideImage) return;

    final draftId = draftData['draftId'] as String?;
    final imageFile = await DraftStore.loadGuideImage(draftData);
    // 読み込んでいる間に別の下書きを開いた・ホームに戻った・別の下絵を選んだ場合は反映しない
    if (!mounted ||
        !_scaleDecided ||
        _currentDraftId != draftId ||
        _guideImage != null) {
      return;
    }

    if (imageFile == null) {
      // 端末内に保存していた頃の下書きで、下絵がすでに消えている場合は知らせない
      if (draftData['hasGuideImage'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('下絵を読み込めませんでした')),
        );
      }
      return;
    }

    setState(() {
      _unrestoredGuideImageDraft = null;
      _guideImage = imageFile;
      _guideImageOpacity =
          (draftData['guideImageOpacity'] as num?)?.toDouble() ?? 0.5;
      _guideImagePosition = Offset(
        (draftData['guideImagePositionDx'] as num?)?.toDouble() ?? 0.0,
        (draftData['guideImagePositionDy'] as num?)?.toDouble() ?? 0.0,
      );
      _guideImageScale =
          (draftData['guideImageScale'] as num?)?.toDouble() ?? 1.0;
      _guideImageLocked = draftData['guideImageLocked'] as bool? ?? false;
    });
  }

  // 途中保存した作品を一覧表示する
  void _showDraftListScreen() async {
    final selectedDraft = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => DraftListScreen(
          onDraftSelected: (draft) {
            Navigator.pop(context, draft);
          },
        ),
      ),
    );

    if (!mounted) return;
    if (selectedDraft != null) {
      _loadDraft(selectedDraft); // 選択された下書きを復元
    }
    // 一覧で下書きが削除されていれば、その軌跡を軌跡リストに戻す
    _reloadDrafts();
  }

  // ─── ルート提案（キャンバス上でスケッチ） ───

  /// スケッチモードを開始する
  ///
  /// キャンバス上でなぞった形を、スケールバーの縮尺で実寸に変換し、
  /// 現在地を始点としたルートを提案する
  void _enterRouteSketchMode() {
    setState(() {
      _isRouteSketchMode = true;
      _routeSketchStrokes = [];
      selectedItem = null;
      _showLayerPanel = false;
    });
    _logCreation(OperationEvent.routeSketchStarted);
  }

  void _exitRouteSketchMode() {
    _logCreation(OperationEvent.routeSketchCancelled,
        {'sketchStrokeCount': _routeSketchStrokes.length});
    setState(() {
      _isRouteSketchMode = false;
      _routeSketchStrokes = [];
    });
  }

  /// 現在のキャンバス状態（ルート提案画面の作品プレビュー用）
  Map<String, dynamic> _buildCurrentCanvasData() {
    final renderBox =
        _boundaryKey.currentContext?.findRenderObject() as RenderBox?;
    final canvasSize = renderBox?.size ?? MediaQuery.of(context).size;
    return {
      'canvasWidth': canvasSize.width,
      'canvasHeight': canvasSize.height,
      'scaleBarDistance': _scaleBarDistanceMeters,
      'trajectories': selectedTrajectories.map((item) {
        return {
          'positions': item.polyline
              .map((p) => {
                    'latitude': p.latitude,
                    'longitude': p.longitude,
                  })
              .toList(),
          'position': {
            'dx': item.position.dx / canvasSize.width,
            'dy': item.position.dy / canvasSize.height,
          },
          'scale': item.scale,
          'rotation': item.rotation,
        };
      }).toList(),
    };
  }

  /// スケールバー上の 1px が表す実距離（メートル）
  double get _metersPerPixel =>
      CanvasScale.metersPerPixel(_scaleBarDistanceMeters);

  /// スケッチの長さ（実寸換算、メートル）
  double _routeSketchLengthMeters() {
    double length = 0.0;
    for (final stroke in _routeSketchStrokes) {
      for (int i = 0; i < stroke.length - 1; i++) {
        length += (stroke[i + 1] - stroke[i]).distance;
      }
    }
    return length * _metersPerPixel;
  }

  /// スケッチを確定し、現在地を始点としたルート提案画面へ遷移
  Future<void> _proceedToRouteGeneration() async {
    final points = _routeSketchStrokes.expand((s) => s).toList();
    if (points.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('歩きたい形をキャンバスになぞってください')),
      );
      return;
    }

    // 操作の記録: スケッチを決めた（長さは実寸のメートル。位置は入れない）
    _logCreation(OperationEvent.routeSketchSubmitted, {
      'sketchLengthM': _routeSketchLengthMeters(),
      'sketchStrokeCount': _routeSketchStrokes.length,
    });

    setState(() => _isLocatingForRoute = true);
    Position current;
    try {
      current = await Geolocator.getCurrentPosition();
    } catch (e) {
      _logCreation(
          OperationEvent.routeSuggestionFailed, {'reason': 'location'});
      if (!mounted) return;
      setState(() => _isLocatingForRoute = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('現在地を取得できませんでした。位置情報の設定を確かめて、もう一度お試しください。')),
      );
      return;
    }
    if (!mounted) return;
    setState(() => _isLocatingForRoute = false);

    final tracedPath = RouteService.convertCanvasSketchToLatLngs(
      points,
      gmaps.LatLng(current.latitude, current.longitude),
      _metersPerPixel,
    );

    // 作品プレビューでスケッチと同じ位置にルートを置くため、スケッチ中心を正規化して渡す
    final canvasData = _buildCurrentCanvasData();
    final xs = points.map((p) => p.dx);
    final ys = points.map((p) => p.dy);
    final sketchCenter = Offset(
      (xs.reduce(math.min) + xs.reduce(math.max)) /
          2 /
          (canvasData['canvasWidth'] as double),
      (ys.reduce(math.min) + ys.reduce(math.max)) /
          2 /
          (canvasData['canvasHeight'] as double),
    );

    final routeResult = await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => RouteGenerationScreen(
          startingPoint: tracedPath.first,
          destination: tracedPath.last,
          tracedPath: tracedPath,
          canvasData: canvasData,
          previewCenter: sketchCenter,
        ),
      ),
    );

    if (!mounted) return;
    // 戻るで戻ってきた場合はスケッチを残したまま描き直せるようにする
    if (routeResult is! Map<String, dynamic> ||
        routeResult['routePath'] == null) {
      return;
    }

    final metadata = routeResult['metadata'];
    final routeSuggestionId =
        metadata is Map ? metadata['routeSuggestionId'] : null;
    final strokes = _strokeSnapshot();
    final leaveChoice = await _confirmLeaveForWalking();
    if (leaveChoice == null) {
      // 操作の記録: 下書きを保存するかの確認でやめた（キャンバスに戻る）
      _logCreation(OperationEvent.routeWalkCancelled,
          {'routeSuggestionId': routeSuggestionId});
      return;
    }
    if (!mounted) return;

    // 操作の記録: ルートを持って記録に移る（制作の回を閉じる）
    _endCreationSession(CreationEndReason.walkRoute,
        fields: {
          'leaveChoice': leaveChoice,
          'draftId': leaveChoice == 'save' ? _lastSavedDraftId : null,
          'routeSuggestionId': routeSuggestionId,
        },
        strokes: strokes);

    // 記録のタブ（または呼び出し元の記録画面）に移り、ルート追従モードで歩けるようにする
    final onWalkRoute = widget.onWalkRoute;
    if (onWalkRoute != null) {
      onWalkRoute(routeResult);
    } else {
      Navigator.pop(context, routeResult);
    }
  }

  /// 歩きに行く前に、制作中のキャンバスを下書き保存するか確認する
  ///
  /// Returns: 歩行に進む場合は選んだもの（'save'・'discard'。軌跡を置いていないときは
  /// 'none'）、やめた場合は null
  Future<String?> _confirmLeaveForWalking() async {
    if (selectedTrajectories.isEmpty) return 'none';

    final choice = await showAdaptiveDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog.adaptive(
        title: const Text('下書きを保存してから歩きますか？'),
        content: const Text('軌跡の記録に移ると、制作中のキャンバスは閉じます。'),
        actions: [
          adaptiveDialogAction(
            context: dialogContext,
            label: '下書き保存',
            isDefault: true,
            onPressed: () => Navigator.pop(dialogContext, 'save'),
          ),
          adaptiveDialogAction(
            context: dialogContext,
            label: '保存しない',
            isDestructive: true,
            onPressed: () => Navigator.pop(dialogContext, 'discard'),
          ),
          adaptiveDialogAction(
            context: dialogContext,
            label: 'キャンセル',
            onPressed: () => Navigator.pop(dialogContext),
          ),
        ],
      ),
    );

    if (choice == 'save') {
      await _saveDraft(draftId: _currentDraftId);
    }
    return choice;
  }

  /// スケッチモード中の下部操作パネル（軌跡リストの代わりに表示）
  ///
  /// 高さは _buildBottomPanel が決めるので、その中に収まるように並べる。
  Widget _buildRouteSketchControls() {
    final lengthKm = _routeSketchLengthMeters() / 1000;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    // スケッチ中の戻る操作は _handleBack でスケッチモードの終了として扱う
    return Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md, vertical: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '歩く距離の目安: 約 ${formatDistanceKm(lengthKm)}',
            textAlign: TextAlign.center,
            maxLines: 1,
            style: textTheme.titleSmall,
          ),
          const SizedBox(height: AppSpacing.xs),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline_rounded,
                    size: 20, color: colorScheme.onSurfaceVariant),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    '描き始めが現在地になります。スケールバーの縮尺で実際の大きさに換算されます',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall
                        ?.copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ),
          Row(
            children: [
              _buildSketchToolButton(
                icon: Icons.close_rounded,
                label: 'やめる',
                onPressed: _isLocatingForRoute ? null : _exitRouteSketchMode,
              ),
              _buildSketchToolButton(
                icon: Icons.undo_rounded,
                label: '戻る',
                onPressed: _routeSketchStrokes.isEmpty
                    ? null
                    : () => setState(() => _routeSketchStrokes.removeLast()),
              ),
              _buildSketchToolButton(
                icon: Icons.delete_outline_rounded,
                label: '全削除',
                onPressed: _routeSketchStrokes.isEmpty
                    ? null
                    : () => setState(() => _routeSketchStrokes.clear()),
              ),
              const SizedBox(width: AppSpacing.sm),
              // 主操作の「決定」だけを目立たせ、他は控えめな道具ボタンにする
              Expanded(
                child: FilledButton.icon(
                  onPressed:
                      _isLocatingForRoute ? null : _proceedToRouteGeneration,
                  // 現在地を調べている間は、押せない状態にして回る印を出す
                  icon: _isLocatingForRoute
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator.adaptive(
                              strokeWidth: 2),
                        )
                      : const Icon(Icons.check_rounded),
                  label: const Text('決定', maxLines: 1),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// スケッチ操作パネルの補助ボタン（アイコンの下にラベルを置く）
  Widget _buildSketchToolButton({
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    // 押せないときは Material 3 の無効の色（onSurface の 38%）にする
    final color = onPressed == null
        ? colorScheme.onSurface.withValues(alpha: 0.38)
        : colorScheme.onSurfaceVariant;
    return Semantics(
      button: true,
      enabled: onPressed != null,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(AppRadius.small),
        child: SizedBox(
          width: 56,
          height: 48,
          // 文字を大きくしてもはみ出さないよう、収まらなければ縮める
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: color),
                Text(
                  label,
                  maxLines: 1,
                  style: Theme.of(context)
                      .textTheme
                      .labelSmall
                      ?.copyWith(color: color),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// キャンバスの上に浮かべるボタンの大きさ（指で触れる範囲 48 に合わせる）
  static const double _canvasButtonSize = 48;

  /// キャンバスの上に浮かべる道具のボタン（下絵・ルート提案・レイヤー・削除）
  ///
  /// キャンバスはダークモードでも明るいままなので、ボタンは自分の面（surface）を持ち、
  /// どちらのモードでも見えるようにする。[isSelected] を渡すと、オンのときアイコンが
  /// primary の色になる
  Widget _buildCanvasButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
    bool? isSelected,
    Color? backgroundColor,
    Color? foregroundColor,
  }) {
    return Material(
      color: backgroundColor ?? Theme.of(context).colorScheme.surface,
      elevation: 3,
      shape: const CircleBorder(),
      child: IconButton(
        icon: Icon(icon),
        tooltip: tooltip,
        isSelected: isSelected,
        color: foregroundColor,
        style: IconButton.styleFrom(
          minimumSize: const Size.square(_canvasButtonSize),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onPressed: onPressed,
      ),
    );
  }

  // ─── スケールバー関連メソッド ───

  /// 軌跡の実世界における最大寸法（メートル）を計算
  double _computeTrajectoryExtentMeters(TransformablePolyline item) {
    return CanvasScale.extentMeters(
      minLat: item.minLat,
      maxLat: item.maxLat,
      minLon: item.minLon,
      maxLon: item.maxLon,
    );
  }

  /// スケールバー設定に基づいて軌跡のスケール値を計算
  double _computeScaleForTrajectory(TransformablePolyline item) {
    final extentMeters = _computeTrajectoryExtentMeters(item);
    if (extentMeters <= 0) return 1.0;
    // 軌跡の描画領域は trajectorySize * 0.8（PolylinePainterの10%パディング考慮）
    return extentMeters / (_metersPerPixel * trajectorySize * 0.8);
  }

  /// キャンバスに置いたときの、軌跡を描く枠の一辺（論理ピクセル）
  ///
  /// 配置時の大きさ（trajectorySize × _computeScaleForTrajectory）と同じ値になる
  double _canvasBoxSide(double extentMeters) => CanvasScale.boxPixels(
      extentMeters, _scaleBarDistanceMeters,
      fallback: trajectorySize);

  /// ドラッグ中のプレビューを指に対してどこに出すか
  ///
  /// プレビューはキャンバス上の実寸で出す。大きい軌跡は中心を指に合わせ、
  /// 小さい軌跡は指で隠れないよう、指の少し上に出す
  Offset _dragFeedbackAnchor(double boxSide) =>
      Offset(boxSide / 2, math.max(boxSide / 2, 56.0));

  /// キャンバスの短辺（論理ピクセル）
  double get _canvasShortSide {
    final renderBox =
        _boundaryKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox != null && renderBox.hasSize) {
      return math.min(renderBox.size.width, renderBox.size.height);
    }
    // キャンバスの描画前は画面幅で代用する（縦持ちでは短辺＝画面幅）
    return MediaQuery.of(context).size.width;
  }

  /// 一覧の軌跡の差し渡し（メートル）。groupId があれば結果を使い回す
  double _extentMetersOf(List<Position> positions, String? groupId) {
    if (groupId == null) return trajectoryExtentMeters(positions);
    return _trajectoryExtentCache[groupId] ??=
        trajectoryExtentMeters(positions);
  }

  /// 現在のスケールで、軌跡を素材として使えるか（大きすぎ・小さすぎの判定）
  TrajectoryFit _fitOf(double extentMeters) => CanvasScale.classify(
      extentMeters, _scaleBarDistanceMeters, _canvasShortSide);

  /// 制作ホームでスケールを決めて、新しいキャンバスを始めるとき
  void _onScaleDecided(double scaleBarDistance) {
    setState(() {
      _scaleBarDistanceMeters = scaleBarDistance;
      _scaleDecided = true;
    });
    _showCoachMarkAfterLayout();
    _startCreationSessionAfterLayout(startKind: 'new');
  }

  /// スケールバーをタップしたとき: 変更できないことと、選び直しの手段を示す
  Future<void> _showScaleLockedDialog() async {
    final canRechoose = widget.fixedScaleBarDistance == null;
    final scaleLabel = CanvasScale.format(_scaleBarDistanceMeters);
    final rechoose = await showAdaptiveDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog.adaptive(
        title: Text(canRechoose ? 'スケールを選び直しますか？' : 'スケールは変更できません'),
        content: Text(canRechoose
            ? 'このキャンバスのスケールは $scaleLabel です。制作中は変更できません。\n'
                '選び直すと、最初から作り直しになります。'
            : 'このキャンバスのスケールは $scaleLabel です。'),
        actions: [
          adaptiveDialogAction(
            context: dialogContext,
            label: '閉じる',
            onPressed: () => Navigator.pop(dialogContext, false),
          ),
          if (canRechoose)
            adaptiveDialogAction(
              context: dialogContext,
              label: '選び直す',
              onPressed: () => Navigator.pop(dialogContext, true),
            ),
        ],
      ),
    );
    if (rechoose != true || !mounted) return;

    // 同じ下絵のままスケールだけ選び直せるよう、下絵は残す
    await _leaveCanvas(keepGuideImage: true, trigger: 'rescale');
  }

  /// キャンバスでの「戻る」操作
  Future<void> _handleBack() async {
    // スケッチ中は画面を離れず、スケッチモードを終了する
    if (_isRouteSketchMode) {
      _exitRouteSketchMode();
      return;
    }
    if (_isLeavingCanvas) return;
    _isLeavingCanvas = true;
    try {
      await _leaveCanvas();
    } finally {
      _isLeavingCanvas = false;
    }
  }

  /// キャンバスを離れて制作ホームに戻る
  ///
  /// 軌跡を配置済みなら、下書き保存するかを先に確認する。
  /// キャンセルされた場合や保存に失敗した場合は、キャンバスに留まる。
  /// [trigger] は操作の記録に入れる、離れるきっかけ（'back'・'rescale'）
  Future<void> _leaveCanvas(
      {bool keepGuideImage = false, String trigger = 'back'}) async {
    // 閉じる前のキャンバスの上の軌跡（下書きに保存すると空になるため先に取る）
    final strokes = _strokeSnapshot();
    var endReason = CreationEndReason.closedWithoutSaving;
    if (selectedTrajectories.isNotEmpty) {
      final choice = await showAdaptiveDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog.adaptive(
          title: const Text('下書きを保存しますか？'),
          content: const Text('保存しないと、今の配置は失われます。'),
          // 選択肢は右に寄せず、ダイアログの幅いっぱいに均等に並べる（Android）
          actionsAlignment: MainAxisAlignment.spaceEvenly,
          actionsOverflowAlignment: OverflowBarAlignment.center,
          actions: [
            adaptiveDialogAction(
              context: dialogContext,
              label: '保存する',
              isDefault: true,
              onPressed: () => Navigator.pop(dialogContext, 'save'),
            ),
            adaptiveDialogAction(
              context: dialogContext,
              label: '保存しない',
              isDestructive: true,
              onPressed: () => Navigator.pop(dialogContext, 'discard'),
            ),
            adaptiveDialogAction(
              context: dialogContext,
              label: 'キャンセル',
              onPressed: () => Navigator.pop(dialogContext),
            ),
          ],
        ),
      );
      if (choice == null || !mounted) return;

      if (choice == 'save') {
        final saved = await _saveDraft(draftId: _currentDraftId);
        if (!saved || !mounted) return;
        endReason = CreationEndReason.savedDraft;
      }
    }

    _endCreationSession(endReason,
        fields: {
          'trigger': trigger,
          'draftId': endReason == CreationEndReason.savedDraft
              ? _lastSavedDraftId
              : null,
        },
        strokes: strokes);

    if (widget.fixedScaleBarDistance != null) {
      // スケールがあらかじめ決められている場合は制作ホームがないので、画面を閉じる
      Navigator.pop(context);
    } else {
      _returnToHome(keepGuideImage: keepGuideImage);
    }
  }

  /// 下絵の設定のパネル（右上の下絵のボタンの下に出す）
  Widget _buildGuideImagePanel() {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Material(
      color: colorScheme.surface,
      elevation: 3,
      borderRadius: BorderRadius.circular(AppRadius.medium),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 下絵の画像を選ぶボタン
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton.icon(
                  icon: Icon(
                    _guideImage != null
                        ? Icons.image_rounded
                        : Icons.add_photo_alternate_rounded,
                    size: 20,
                  ),
                  label: Text(_guideImage != null ? '変更' : '画像を選択'),
                  onPressed: _pickGuideImage,
                ),
                // 表示・非表示の切り替え（画像を設定しているときだけ）
                if (_guideImage != null)
                  IconButton(
                    icon: const Icon(Icons.visibility_off_rounded),
                    selectedIcon: const Icon(Icons.visibility_rounded),
                    isSelected: _guideImageVisible,
                    tooltip: _guideImageVisible ? '非表示にする' : '表示する',
                    onPressed: _toggleGuideImageVisibility,
                  ),
              ],
            ),
            // 不透明度と、位置・サイズの固定（画像を設定しているときだけ）
            if (_guideImage != null) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                '不透明度',
                style: textTheme.bodySmall
                    ?.copyWith(color: colorScheme.onSurfaceVariant),
              ),
              SizedBox(
                width: 150,
                child: Slider.adaptive(
                  value: _guideImageOpacity,
                  min: 0.1,
                  max: 1.0,
                  divisions: 9,
                  label: '${(_guideImageOpacity * 100).toInt()}%',
                  onChangeStart: (_) =>
                      _guideImageOpacityStart = _guideImageOpacity,
                  onChanged: (value) {
                    setState(() {
                      _guideImageOpacity = value;
                    });
                  },
                  onChangeEnd: (_) => _logGuideImageOpacityChanged(),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _guideImageLocked
                        ? Icons.lock_rounded
                        : Icons.lock_open_rounded,
                    size: 20,
                    color: _guideImageLocked
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  const Text('位置・サイズ固定'),
                  Switch.adaptive(
                    value: _guideImageLocked,
                    onChanged: (value) {
                      setState(() {
                        _guideImageLocked = value;
                      });
                      _logCreation(OperationEvent.guideImageLockedChanged,
                          {'locked': value});
                    },
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// レイヤーパネルを構築（右側オーバーレイ）
  Widget _buildLayerPanel() {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Material(
      color: colorScheme.surface,
      elevation: 3,
      borderRadius: BorderRadius.circular(AppRadius.medium),
      clipBehavior: Clip.antiAlias,
      child: Container(
        width: 80,
        constraints: const BoxConstraints(maxHeight: 220),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Text('レイヤー', style: textTheme.labelSmall),
            ),
            const Divider(height: 1, thickness: 1),
            Flexible(
              child: selectedTrajectories.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      child: Text(
                        '軌跡なし',
                        style: textTheme.labelSmall
                            ?.copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                    )
                  : ReorderableListView.builder(
                      shrinkWrap: true,
                      physics: const ClampingScrollPhysics(),
                      buildDefaultDragHandles: false,
                      padding: EdgeInsets.zero,
                      itemCount: selectedTrajectories.length,
                      onReorder: (oldIndex, newIndex) {
                        // 一覧は上がいちばん上の軌跡（配列とは逆の順）
                        final fromIndex =
                            selectedTrajectories.length - 1 - oldIndex;
                        final moved = selectedTrajectories[fromIndex];
                        setState(() {
                          final displayList =
                              selectedTrajectories.reversed.toList();
                          if (oldIndex < newIndex) newIndex--;
                          final item = displayList.removeAt(oldIndex);
                          displayList.insert(newIndex, item);
                          selectedTrajectories = displayList.reversed.toList();
                        });
                        _logLayerOrderChange(
                            moved, fromIndex, 'dragLayerPanel');
                      },
                      itemBuilder: (context, panelIndex) {
                        final arrayIndex =
                            selectedTrajectories.length - 1 - panelIndex;
                        final traj = selectedTrajectories[arrayIndex];
                        final isSelected = selectedItem == traj;
                        return ReorderableDelayedDragStartListener(
                          key: ValueKey(traj),
                          index: panelIndex,
                          child: _buildLayerItem(traj, isSelected),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  /// レイヤーパネルの1アイテムを構築
  ///
  /// 軌跡は小さなキャンバスとして、キャンバスと同じ背景と軌跡の色で描く。
  /// 選択中の軌跡は、キャンバスと同じハイライトの色で示す
  Widget _buildLayerItem(TransformablePolyline traj, bool isSelected) {
    final colorScheme = Theme.of(context).colorScheme;
    final appColors = context.appColors;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        final fromIndex = selectedTrajectories.indexOf(traj);
        setState(() {
          selectedItem = traj;
          selectedTrajectories.remove(traj);
          selectedTrajectories.add(traj);
        });
        _logLayerOrderChange(traj, fromIndex, 'tapLayerPanel');
      },
      child: Container(
        color: isSelected
            ? appColors.strokeHighlight.withValues(alpha: 0.08)
            : null,
        padding: const EdgeInsets.all(AppSpacing.xs),
        child: Container(
          decoration: BoxDecoration(
            color: appColors.canvasBackground,
            borderRadius: BorderRadius.circular(AppRadius.small),
            border: Border.all(
              color: isSelected
                  ? appColors.strokeHighlight
                  : colorScheme.outlineVariant,
              width: isSelected ? 1.5 : 1.0,
            ),
          ),
          child: Transform.rotate(
            angle: traj.rotation,
            child: CustomPaint(
              size: const Size(72, 54),
              painter: PolylinePainter(
                positions: traj.polyline,
                minLat: traj.minLat,
                maxLat: traj.maxLat,
                minLon: traj.minLon,
                maxLon: traj.maxLon,
                color: isSelected
                    ? appColors.strokeHighlight
                    : appColors.strokeNormal,
                strokeWidth: 2.0,
              ),
            ),
          ),
        ),
      ),
    );
  }

  // 最後に知らせた「キャンバスを開いているか」
  bool? _notifiedCanvasOpen;

  /// キャンバスを開いているか（スケールを決めたか）を、変わったときだけ知らせる
  void _notifyCanvasOpen() {
    final callback = widget.onCanvasOpenChanged;
    final open = _scaleDecided;
    if (callback == null || _notifiedCanvasOpen == open) return;
    _notifiedCanvasOpen = open;
    // build の途中で親の状態を変えないよう、描き終えてから知らせる
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) callback(open);
    });
  }

  @override
  Widget build(BuildContext context) {
    _notifyCanvasOpen();
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final appColors = context.appColors;
    double screenWidth = MediaQuery.of(context).size.width;

    final double expandedTouchArea = trajectorySize * 1.5; // 回転時の角もカバーできるように拡大
    final double touchAreaOffset =
        (expandedTouchArea - trajectorySize) / 2; // 中央に配置するためのオフセット

    // キャンバスに入る前の制作ホーム: 新しいキャンバスのスケールを選ぶか、下書きを開く
    if (!_scaleDecided) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('作品の制作'),
          actions: [
            IconButton(
              icon: const Icon(Icons.help_outline_rounded),
              tooltip: '作品の作り方',
              onPressed: _openTutorial,
            ),
          ],
        ),
        body: _buildHome(),
      );
    }

    // キャンバスからの「戻る」は、記録画面ではなく制作ホームに戻す
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack();
      },
      child: Scaffold(
      appBar: AppBar(
        // タブの最初の画面では戻るボタンが自動では出ないため、明示する
        leading: BackButton(onPressed: _handleBack),
        title: Text(_isRouteSketchMode ? 'ルートの形をスケッチ' : '作品の制作'),
        actions: [
          PopupMenuButton<String>(
            key: _menuButtonKey,
            tooltip: 'メニュー',
            onSelected: (value) {
              if (value == 'save') {
                _saveArtwork(); // 作品の保存
              } else if (value == 'save_draft') {
                _saveDraftAndReturnToHome(); // 上書き保存してホームへ
              } else if (value == 'load_draft') {
                _showDraftListScreen(); // 途中保存一覧
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: 'save',
                child: Text('保存'),
              ),
              PopupMenuItem(
                value: 'save_draft',
                child: Text('下書き保存'),
              ),
              PopupMenuItem(
                value: 'load_draft',
                child: Text('下書き一覧'),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          // 上部: キャンバス部分
          Expanded(
            child: Stack(
              children: [
                Container(
                  width: screenWidth,
                  color: appColors.canvasBackground,
                  child: DragTarget<Map<String, dynamic>>(
                    onAcceptWithDetails: (details) {
                      // ドロップされた軌跡データを受け取る
                      final trajectoryData = details.data;
                      final positions =
                          trajectoryData['positions'] as List<Position>;
                      final groupId = trajectoryData['groupId'] as String?;

                      // ドロップ位置を計算（キャンバス上の位置）
                      final RenderBox? renderBox = _boundaryKey.currentContext
                          ?.findRenderObject() as RenderBox?;
                      if (renderBox != null) {
                        // details.offset はドラッグ中のプレビューの左上。
                        // プレビューは実寸なので、その中心に軌跡の中心を合わせれば、
                        // 見えていた場所・大きさのままキャンバスに置かれる
                        final feedbackSide =
                            (trajectoryData['feedbackSide'] as num?)
                                    ?.toDouble() ??
                                0.0;
                        final localPosition =
                            renderBox.globalToLocal(details.offset) +
                                Offset(feedbackSide / 2, feedbackSide / 2);

                        setState(() {
                          // 軌跡リストに出さないよう、配置中の軌跡として記録する
                          if (groupId != null) {
                            temporarilyUsedGroupIds.add(groupId);
                            print("📌 軌跡を配置中に追加: $groupId");
                          }

                          final newTrajectory = TransformablePolyline(
                            positions,
                            localPosition, // ドロップ位置に配置
                            groupId: groupId,
                            placedAt: DateTime.now(),
                          );
                          newTrajectory.scale =
                              _computeScaleForTrajectory(newTrajectory);
                          selectedTrajectories.add(newTrajectory);
                          selectedItem = newTrajectory;
                        });

                        final fit =
                            _fitOf(_extentMetersOf(positions, groupId));
                        // 操作の記録: 軌跡を置いた（listIndex は軌跡リストの何番目か）
                        _logCreation(OperationEvent.strokePlaced, {
                          ..._strokeLogFields(selectedTrajectories.last),
                          'layerIndex': selectedTrajectories.length - 1,
                          'listIndex': trajectoryData['listIndex'],
                          'sortOrder': _sortOrder.name,
                          'recordedAt': positions.isEmpty
                              ? null
                              : positions.first.timestamp
                                  .millisecondsSinceEpoch,
                          'fit': fit.name,
                        });
                        if (fit != TrajectoryFit.usable) {
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(SnackBar(
                              content: Text(
                                  'この軌跡はスケール ${CanvasScale.format(_scaleBarDistanceMeters)} では'
                                  '${fit == TrajectoryFit.tooLarge ? '大きすぎます' : '小さすぎます'}'),
                            ));
                        }
                      }
                    },
                    builder: (context, candidateData, rejectedData) {
                      return GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onTap: () {
                          // キャンバスの白い部分をタップした場合、選択状態を解除
                          setState(() {
                            selectedItem = null;
                          });
                        },
                        child: RepaintBoundary(
                          key: _boundaryKey,
                          child: Stack(
                            children: [
                              // 下絵のレイヤー（移動・拡大縮小可能、固定可能、表示・非表示切り替え可能）
                              if (_guideImage != null && _guideImageVisible)
                                Positioned.fill(
                                  child: GestureDetector(
                                    behavior: _guideImageLocked
                                        ? HitTestBehavior.translucent
                                        : HitTestBehavior.translucent,
                                    onScaleStart: _guideImageLocked
                                        ? null
                                        : (details) {
                                            _guideImageLastScale =
                                                _guideImageScale;
                                            _guideImageMoveStart = (
                                              _guideImagePosition,
                                              _guideImageScale
                                            );
                                          },
                                    onScaleUpdate: _guideImageLocked
                                        ? null
                                        : (details) {
                                            setState(() {
                                              // 移動処理
                                              _guideImagePosition +=
                                                  details.focalPointDelta;
                                              // スケール処理（ピンチ操作）
                                              if ((details.scale - 1.0).abs() >
                                                  0.01) {
                                                final newScale =
                                                    _guideImageLastScale *
                                                        details.scale;
                                                _guideImageScale =
                                                    newScale.clamp(0.2, 3.0);
                                              }
                                            });
                                          },
                                    onScaleEnd: _guideImageLocked
                                        ? null
                                        : (_) => _logGuideImageMoved(),
                                    child: ClipRect(
                                      child: Transform.translate(
                                        offset: _guideImagePosition,
                                        child: Transform.scale(
                                          scale: _guideImageScale,
                                          child: Opacity(
                                            opacity: _guideImageOpacity,
                                            child: Image.file(
                                              _guideImage!,
                                              width: MediaQuery.of(context)
                                                  .size
                                                  .width,
                                              fit: BoxFit.fitWidth,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ...selectedTrajectories.map((item) {
                                final isSelected = selectedItem == item;

                                return Positioned(
                                  left:
                                      item.position.dx - expandedTouchArea / 2,
                                  top: item.position.dy - expandedTouchArea / 2,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () {
                                      final fromIndex =
                                          selectedTrajectories.indexOf(item);
                                      setState(() {
                                        selectedItem = item;
                                        selectedTrajectories.remove(item);
                                        selectedTrajectories.add(item);
                                      });
                                      _logLayerOrderChange(
                                          item, fromIndex, 'tapCanvas');
                                    },
                                    onScaleStart: (details) {
                                      // 選択された軌跡のみ回転操作を受け入れる
                                      if (isSelected) {
                                        _moveStartPosition = item.position;
                                        setState(() {
                                          item.lastRotation = item.rotation;
                                          item.lastScale = item.scale;
                                          isRotating = false;
                                          isScaling = false;
                                        });
                                      }
                                    },
                                    onScaleUpdate: (details) {
                                      // 選択された軌跡のみ更新する（移動のみ）
                                      if (isSelected) {
                                        final bool hasPositionChange =
                                            details.focalPointDelta.distance >
                                                0.5;

                                        if (hasPositionChange) {
                                          setState(() {
                                            // 移動処理のみ
                                            item.position +=
                                                details.focalPointDelta;
                                          });
                                        }
                                      }
                                    },
                                    onScaleEnd: (_) {
                                      if (isSelected) {
                                        setState(() {
                                          isRotating = false;
                                          isScaling = false;
                                          item.lastRotation = item.rotation;
                                          item.lastScale = item.scale;
                                        });
                                        _logStrokeMoved(item);
                                      }
                                    },
                                    child: Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        Container(
                                          width: expandedTouchArea,
                                          height: expandedTouchArea,
                                          color: Colors.transparent,
                                        ),
                                        Positioned(
                                          left: touchAreaOffset,
                                          top: touchAreaOffset,
                                          child: Transform.rotate(
                                            angle: item.rotation,
                                            alignment: Alignment.center,
                                            child: Container(
                                              width: trajectorySize,
                                              height: trajectorySize,
                                              decoration: BoxDecoration(
                                                border: selectedItem == item
                                                    ? Border.all(
                                                        color: isRotating
                                                            ? appColors
                                                                .strokeRotating
                                                            : appColors
                                                                .strokeHighlight,
                                                        width: 2.0,
                                                      )
                                                    : null,
                                              ),
                                              child: Transform.scale(
                                                scale: item.scale,
                                                alignment: Alignment.center,
                                                child: CustomPaint(
                                                  size: Size(trajectorySize,
                                                      trajectorySize),
                                                  painter: PolylinePainter(
                                                    positions: item.polyline,
                                                    minLat: item.minLat,
                                                    maxLat: item.maxLat,
                                                    minLon: item.minLon,
                                                    maxLon: item.maxLon,
                                                    strokeWidth:
                                                        4.0 / item.scale,
                                                    color: isSelected
                                                        ? appColors
                                                            .strokeHighlight
                                                        : appColors
                                                            .strokeNormal,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        // 回転ハンドル（選択時のみ表示）
                                        if (isSelected)
                                          Builder(
                                            builder: (context) {
                                              // 赤枠の右上角の位置を計算
                                              // 中心からの距離（対角線の半分）
                                              final double radius =
                                                  trajectorySize /
                                                      2 *
                                                      math.sqrt(2);
                                              // 右上は-45度（-π/4）、回転角度を加算
                                              final double handleAngle =
                                                  -math.pi / 4 + item.rotation;
                                              // 中心位置
                                              final double centerX =
                                                  expandedTouchArea / 2;
                                              final double centerY =
                                                  expandedTouchArea / 2;
                                              // ハンドルの中心が赤枠の角に来るよう、触れる範囲の半分だけずらす。
                                              // 見た目は 28 の円、指で触れる範囲は 48 にする
                                              const double handleSize = 28.0;
                                              const double handleHitSize =
                                                  _canvasButtonSize;
                                              final double handleX = centerX +
                                                  radius *
                                                      math.cos(handleAngle) -
                                                  handleHitSize / 2;
                                              final double handleY = centerY +
                                                  radius *
                                                      math.sin(handleAngle) -
                                                  handleHitSize / 2;
                                              final Color handleColor =
                                                  isRotating
                                                      ? appColors.strokeRotating
                                                      : appColors
                                                          .strokeHighlight;

                                              return Positioned(
                                                left: handleX,
                                                top: handleY,
                                                child: GestureDetector(
                                                  behavior:
                                                      HitTestBehavior.opaque,
                                                  onPanStart: (details) {
                                                    // ドラッグ開始時の角度を記録
                                                    final Offset center =
                                                        Offset(
                                                            centerX, centerY);
                                                    final Offset touchOffset =
                                                        Offset(handleX,
                                                                handleY) +
                                                            details
                                                                .localPosition;
                                                    _rotationStartAngle =
                                                        math.atan2(
                                                      touchOffset.dy -
                                                          center.dy,
                                                      touchOffset.dx -
                                                          center.dx,
                                                    );
                                                    item.lastRotation =
                                                        item.rotation;
                                                    _rotationStartValue =
                                                        item.rotation;
                                                    setState(() {
                                                      _isRotationHandleDragging =
                                                          true;
                                                      isRotating = true;
                                                    });
                                                  },
                                                  onPanUpdate: (details) {
                                                    if (_isRotationHandleDragging &&
                                                        _rotationStartAngle !=
                                                            null) {
                                                      // グローバル座標で計算
                                                      final RenderBox?
                                                          renderBox =
                                                          context.findRenderObject()
                                                              as RenderBox?;
                                                      if (renderBox != null) {
                                                        // 軌跡の中心をグローバル座標で取得
                                                        final Offset
                                                            itemGlobalCenter =
                                                            Offset(
                                                          item.position.dx,
                                                          item.position.dy,
                                                        );
                                                        // 現在のタッチ位置のグローバル座標
                                                        final Offset
                                                            touchGlobal =
                                                            details
                                                                .globalPosition;
                                                        // キャンバスのオフセットを考慮（Positioned内での相対位置調整）
                                                        final RenderBox?
                                                            stackBox =
                                                            _boundaryKey
                                                                    .currentContext
                                                                    ?.findRenderObject()
                                                                as RenderBox?;
                                                        if (stackBox != null) {
                                                          final Offset
                                                              stackGlobal =
                                                              stackBox
                                                                  .localToGlobal(
                                                                      Offset
                                                                          .zero);
                                                          final Offset
                                                              adjustedTouch =
                                                              touchGlobal -
                                                                  stackGlobal;
                                                          final Offset
                                                              adjustedCenter =
                                                              itemGlobalCenter;

                                                          // 現在の角度を計算
                                                          final double
                                                              currentAngle =
                                                              math.atan2(
                                                            adjustedTouch.dy -
                                                                adjustedCenter
                                                                    .dy,
                                                            adjustedTouch.dx -
                                                                adjustedCenter
                                                                    .dx,
                                                          );
                                                          // 角度の差分を計算
                                                          final double
                                                              deltaAngle =
                                                              currentAngle -
                                                                  _rotationStartAngle!;
                                                          setState(() {
                                                            item.rotation =
                                                                item.lastRotation +
                                                                    deltaAngle;
                                                          });
                                                        }
                                                      }
                                                    }
                                                  },
                                                  onPanEnd: (details) {
                                                    setState(() {
                                                      _isRotationHandleDragging =
                                                          false;
                                                      isRotating = false;
                                                      _rotationStartAngle =
                                                          null;
                                                      item.lastRotation =
                                                          item.rotation;
                                                    });
                                                    _logStrokeRotated(item);
                                                  },
                                                  child: SizedBox.square(
                                                    dimension: handleHitSize,
                                                    child: Center(
                                                      child: Material(
                                                        color:
                                                            colorScheme.surface,
                                                        elevation: 3,
                                                        shape: CircleBorder(
                                                          side: BorderSide(
                                                            color: handleColor,
                                                            width: 2.0,
                                                          ),
                                                        ),
                                                        child: SizedBox.square(
                                                          dimension: handleSize,
                                                          child: Icon(
                                                            Icons
                                                                .rotate_right_rounded,
                                                            size: 18,
                                                            color: handleColor,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              );
                                            },
                                          ),
                                      ],
                                    ),
                                  ),
                                );
                              }).toList(),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                // ルート提案用スケッチレイヤー（キャンバス全面でなぞりを受け付ける）
                if (_isRouteSketchMode)
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanStart: (details) {
                        setState(() {
                          _routeSketchStrokes.add([details.localPosition]);
                        });
                      },
                      onPanUpdate: (details) {
                        setState(() {
                          _routeSketchStrokes.last.add(details.localPosition);
                        });
                      },
                      child: CustomPaint(
                        painter: _RouteSketchPainter(
                          _routeSketchStrokes,
                          lineColor: appColors.routeSketch,
                          startColor: appColors.routeSketchStart,
                          endColor: appColors.routeSketchEnd,
                        ),
                        size: Size.infinite,
                      ),
                    ),
                  ),
                // 選んだ軌跡をキャンバスから外すボタン（外した軌跡は一覧に戻る）
                if (selectedItem != null && !_isRouteSketchMode)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: Padding(
                      padding:
                          const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                      child: _buildCanvasButton(
                        icon: Icons.delete_rounded,
                        tooltip: 'キャンバスから外す',
                        backgroundColor: colorScheme.errorContainer,
                        foregroundColor: colorScheme.onErrorContainer,
                        onPressed: _removeSelectedTrajectory,
                      ),
                    ),
                  ),
                // スケールバー（常時表示、画面左上）。制作中は変更できない
                Positioned(
                  top: AppSpacing.sm,
                  left: AppSpacing.sm,
                  child: Container(
                    key: _scaleBarKey,
                    child: CanvasScaleBar(
                      distanceMeters: _scaleBarDistanceMeters,
                      onTap: _isRouteSketchMode ? null : _showScaleLockedDialog,
                    ),
                  ),
                ),
                // 右上のボタン（下絵の設定・ルート提案・レイヤー）
                if (!_isRouteSketchMode)
                  Positioned(
                    top: AppSpacing.sm,
                    right: AppSpacing.sm,
                    child: Row(
                      key: _rightButtonsKey,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildCanvasButton(
                          icon: Icons.add_photo_alternate_rounded,
                          tooltip: '下絵の設定',
                          isSelected: _showGuideImagePanel,
                          onPressed: () {
                            setState(() {
                              _showGuideImagePanel = !_showGuideImagePanel;
                              // 同じ場所に出すので、レイヤーのパネルは閉じる
                              if (_showGuideImagePanel) _showLayerPanel = false;
                            });
                          },
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        _buildCanvasButton(
                          icon: Icons.route_rounded,
                          tooltip: 'ルートを提案',
                          onPressed: _enterRouteSketchMode,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        _buildCanvasButton(
                          icon: Icons.layers_rounded,
                          tooltip: 'レイヤー',
                          isSelected: _showLayerPanel,
                          onPressed: () {
                            setState(() {
                              _showLayerPanel = !_showLayerPanel;
                              // 同じ場所に出すので、下絵のパネルは閉じる
                              if (_showLayerPanel) _showGuideImagePanel = false;
                            });
                          },
                        ),
                      ],
                    ),
                  ),
                // 右上のボタンの下のパネル（下絵の設定・レイヤー）。
                // 同じ場所に出すので、どちらか一方だけを開く
                if (_showGuideImagePanel && !_isRouteSketchMode)
                  Positioned(
                    top: AppSpacing.sm * 2 + _canvasButtonSize,
                    right: AppSpacing.sm,
                    child: _buildGuideImagePanel(),
                  ),
                if (_showLayerPanel && !_isRouteSketchMode)
                  Positioned(
                    top: AppSpacing.sm * 2 + _canvasButtonSize,
                    right: AppSpacing.sm,
                    child: _buildLayerPanel(),
                  ),
                // スケッチ中であることの表示（スケールバーと重ならないよう右上）
                if (_isRouteSketchMode)
                  Positioned(
                    top: AppSpacing.sm,
                    right: AppSpacing.sm,
                    child: IgnorePointer(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md, vertical: AppSpacing.xs),
                        decoration: BoxDecoration(
                          color: colorScheme.tertiaryContainer,
                          borderRadius: BorderRadius.circular(AppRadius.small),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.edit_rounded,
                                size: 20,
                                color: colorScheme.onTertiaryContainer),
                            const SizedBox(width: AppSpacing.xs),
                            Text(
                              'スケッチモード',
                              style: textTheme.labelLarge?.copyWith(
                                  color: colorScheme.onTertiaryContainer),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          // 下部: 軌跡リスト（スケッチ中は操作パネル）
          _buildBottomPanel(
            child: _isRouteSketchMode
                ? _buildRouteSketchControls()
                : _buildTrajectoryList(),
          ),
        ],
      ),
      ),
    );
  }

  /// 画面下部のパネルの高さ（セーフエリアを除く）
  static const double _bottomPanelHeight = 120.0;

  /// 画面下部のパネル（軌跡リスト／スケッチ操作）の枠
  ///
  /// 高さはここだけで決め、中身は与えられた高さに収める。中身ごとに高さが変わると
  /// キャンバス領域が伸び縮みし、表示を切り替えるたびにキャンバスがずれるため。
  /// 制作ホームでのキャンバスの大きさの計算（_buildHome）も、この高さを前提にしている。
  ///
  /// 画面に置く面なので影は付けず、キャンバスとは面の色の違いで分ける。
  /// 中のボタンを押したときの波紋が見えるよう、Material を面にする
  Widget _buildBottomPanel({required Widget child}) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    return Material(
      key: _trajectoryListKey,
      color: Theme.of(context).colorScheme.surface,
      child: SizedBox(
        height: _bottomPanelHeight + bottomPadding,
        child: Padding(
          padding: EdgeInsets.only(bottom: bottomPadding),
          child: child,
        ),
      ),
    );
  }

  /// まだ作品に使っていない手持ちの軌跡（アプリで記録したもの + 取り込んだもの）を、
  /// 選んでいる並び順（_sortOrder）で返す
  ///
  /// 完成作品・下書き（いま開いているものを除く）に使われている軌跡と、
  /// キャンバスに配置中の軌跡は除く。
  /// label はタイルに出す文字で、距離で並べているときは距離、それ以外は記録した日付
  /// （今年なら月日だけ、去年以前なら年も付ける）
  List<Map<String, dynamic>> _availableTrajectories() {
    final origin = _sortOrigin;
    final sorted = sortTrajectories(
      _trajectories.where((trajectory) =>
          !_artworkUsedGroupIds.contains(trajectory.id) &&
          !_draftUsedGroupIds.contains(trajectory.id) &&
          !temporarilyUsedGroupIds.contains(trajectory.id)),
      _sortOrder,
      distanceFromHere: origin == null
          ? null
          : (trajectory) =>
              _distanceFromSortOriginCache[trajectory.id] ??=
                  distanceToTrajectoryMeters(trajectory.points,
                      origin.latitude, origin.longitude),
    );
    return [
      for (final trajectory in sorted)
        {
          'positions': trajectory.points,
          'date': DateFormat('yyyy/MM/dd')
              .format(trajectory.startedAt.toLocal()),
          'label': _sortOrder.isByDistance
              ? formatDistanceKm(trajectory.distanceKm)
              : formatListDate(trajectory.startedAt),
          'groupId': trajectory.id,
        },
    ];
  }

  /// 軌跡リストの並び順を変える
  ///
  /// 近い順は、選ぶたびに現在地を取り直す。取れなかったときは、前の並び順のままにする
  Future<void> _changeSortOrder(TrajectorySortOrder order) async {
    if (order == TrajectorySortOrder.nearest) {
      setState(() => _isLocatingForSort = true);
      final position = await _currentPositionForSort();
      if (!mounted) return;
      setState(() => _isLocatingForSort = false);
      if (position == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('現在地を取得できませんでした。位置情報の設定を確かめて、もう一度お試しください。')),
        );
        return;
      }
      _sortOrigin = position;
      _distanceFromSortOriginCache.clear();
    }
    final previousOrder = _sortOrder;
    setState(() => _sortOrder = order);
    _logCreation(OperationEvent.trajectoryListSorted,
        {'order': order.name, 'from': previousOrder.name});
    // 並べ替えた一覧は、先頭から見せる
    if (_trajectoryListScrollController.hasClients) {
      _trajectoryListScrollController.jumpTo(0);
    }
  }

  /// 近い順に並べるための現在地。取れなければ null
  ///
  /// 記録していない間は位置を取らない（#127）ため、近い順を選んだときにだけ 1 回取る。
  /// 並べるには数百 m の精度で足りるので、精度は中くらいにして早く取る。
  /// 端末が 5 分以内に取った位置を持っていれば、それを使う
  Future<Position?> _currentPositionForSort() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        return null;
      }
      final last = await Geolocator.getLastKnownPosition();
      if (last != null &&
          DateTime.now().difference(last.timestamp) <
              const Duration(minutes: 5)) {
        return last;
      }
      return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 15),
        ),
      );
    } catch (e) {
      debugPrint('近い順のための現在地を取得できませんでした: $e');
      return null;
    }
  }

  /// 制作ホーム（キャンバスに入る前に表示）
  Widget _buildHome() {
    // 推奨スケールは手持ちの軌跡から求めるため、読み込みを待つ
    if (_isTrajectoryListLoading) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }

    final trajectories = _availableTrajectories()
        .map((t) => t['positions'] as List<Position>)
        .where((positions) => positions.isNotEmpty)
        .toList();

    return Builder(builder: (context) {
      // 制作キャンバスは、AppBar と画面下部のパネルを除いた領域になる。
      // 制作ホームには下のナビゲーションバーが出るが、キャンバスを開くとバーは隠れるため、
      // ホームの領域ではなく画面全体の寸法から、キャンバスを開いたときの大きさを求める
      final view = MediaQueryData.fromView(View.of(context));
      final appBarHeight =
          AppBarTheme.of(context).toolbarHeight ?? kToolbarHeight;
      final canvasSize = Size(
        view.size.width,
        math.max(
            0.0,
            view.size.height -
                view.padding.top -
                appBarHeight -
                _bottomPanelHeight -
                view.padding.bottom),
      );
      return ArtworkHomeView(
        trajectories: trajectories,
        canvasSize: canvasSize,
        drafts: _drafts,
        pointsOf: (trajectoryId) => _trajectoriesById[trajectoryId]?.points,
        onCreate: _onScaleDecided,
        onOpenDraft: _loadDraft,
        onDeleteDraft: _deleteDraftFromHome,
        showTutorialCard: _showTutorialCard,
        onStartTutorial: _openTutorial,
        onDismissTutorialCard: _dismissTutorialCard,
      );
    });
  }

  /// 画面下部に表示する軌跡リストを構築（高さは _buildBottomPanel が決める）
  Widget _buildTrajectoryList() {
    if (_isTrajectoryListLoading) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }

    final allTrajectories = _availableTrajectories();

    if (allTrajectories.isEmpty) {
      return const Center(child: Text('利用可能な軌跡がありません'));
    }

    // ドラッグ中のプレビューを、キャンバスに置かれる実寸で出すための大きさ。
    // 今のスケールで大きすぎる・小さすぎる軌跡も、ドラッグすると大きさが分かるため、
    // 一覧では印を付けない
    for (final trajectory in allTrajectories) {
      trajectory['boxSide'] = _canvasBoxSide(_extentMetersOf(
          trajectory['positions'] as List<Position>,
          trajectory['groupId'] as String?));
    }

    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final appColors = context.appColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 見出しの行：左に操作の説明、右に並び順のチップ。
        // 高さはチップの高さ（32）で、下の軌跡のタイル（85）と合わせてパネルに収まる。
        // チップは背景が無いので、右の余白はチップの中の余白と合わせて左の余白（md）と揃える
        Padding(
          padding: const EdgeInsets.only(
              left: AppSpacing.md, right: AppSpacing.xs),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
                minHeight: TrajectorySortChip.height),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '軌跡を上へドラッグして配置',
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.labelMedium
                        ?.copyWith(color: colorScheme.onSurfaceVariant),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                TrajectorySortChip(
                  order: _sortOrder,
                  isLocating: _isLocatingForSort,
                  onSelected: _changeSortOrder,
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            controller: _trajectoryListScrollController,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
            itemCount: allTrajectories.length,
            itemBuilder: (context, index) {
              final trajectory = allTrajectories[index];
              final List<Position> positions = trajectory['positions'];
              final String date = trajectory['date'];
              final String label = trajectory['label'];
              final String? groupId = trajectory['groupId'];
              final double boxSide = trajectory['boxSide'];
              // タイルは形が分かるよう、軌跡をタイルいっぱいに描く（縮尺は揃えない）
              final Widget tile = _buildTrajectoryTile(positions, label);

              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                // 上へ引くとすぐ動く（横に引けば一覧が流れる。#124）
                child: UpwardDraggable<Map<String, dynamic>>(
                  data: {
                    'positions': positions,
                    'groupId': groupId,
                    'feedbackSide': boxSide,
                    'listIndex': index,
                  },
                  dragAnchorStrategy: (draggable, context, position) =>
                      _dragFeedbackAnchor(boxSide),
                  // ドラッグ中は、キャンバスに置かれる実寸の軌跡を見せる
                  feedback: IgnorePointer(
                    child: Opacity(
                      opacity: 0.8,
                      child: SizedBox(
                        width: boxSide,
                        height: boxSide,
                        child: ScaledTrajectory(
                          positions: positions,
                          boxSide: boxSide,
                          strokeWidth: 4.0,
                          color: appColors.strokeHighlight,
                        ),
                      ),
                    ),
                  ),
                  childWhenDragging: Opacity(opacity: 0.5, child: tile),
                  // タップで、どこで記録した軌跡かを地図で見せる
                  onTap: () {
                    _logCreation(OperationEvent.trajectoryMapViewed, {
                      'trajectoryId': groupId,
                      'listIndex': index,
                      'sortOrder': _sortOrder.name,
                    });
                    _showTrajectoryMapDialog(
                        context, positions, date, groupId);
                  },
                  // 操作の記録: 引き始めた・置かずに離した（置いたときは stroke_placed）
                  onDragStarted: () =>
                      _logCreation(OperationEvent.strokeDragStarted, {
                    'trajectoryId': groupId,
                    'listIndex': index,
                    'sortOrder': _sortOrder.name,
                  }),
                  onDragCanceled: () =>
                      _logCreation(OperationEvent.strokeDragCancelled, {
                    'trajectoryId': groupId,
                    'listIndex': index,
                  }),
                  child: tile,
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  /// 軌跡タイルを構築
  ///
  /// [label]: 形の下に出す文字（記録した日付か距離。並び順に合わせる）
  Widget _buildTrajectoryTile(List<Position> positions, String label) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final appColors = context.appColors;
    return Container(
      width: 70,
      height: 85,
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadius.small),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      child: Column(
        children: [
          Expanded(
            child: CustomPaint(
              size: const Size(60, 55),
              painter: PolylinePainter(
                positions: positions,
                minLat: positions
                    .map((p) => p.latitude)
                    .reduce((a, b) => a < b ? a : b),
                maxLat: positions
                    .map((p) => p.latitude)
                    .reduce((a, b) => a > b ? a : b),
                minLon: positions
                    .map((p) => p.longitude)
                    .reduce((a, b) => a < b ? a : b),
                maxLon: positions
                    .map((p) => p.longitude)
                    .reduce((a, b) => a > b ? a : b),
                color: appColors.strokeNormal,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.labelSmall
                  ?.copyWith(color: colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }

  /// 軌跡の地図情報をポップアップで表示するダイアログ
  void _showTrajectoryMapDialog(
    BuildContext context,
    List<Position> positions,
    String date,
    String? groupId,
  ) {
    if (positions.isEmpty) return;

    // 軌跡の境界を計算
    final double minLat =
        positions.map((p) => p.latitude).reduce((a, b) => a < b ? a : b);
    final double maxLat =
        positions.map((p) => p.latitude).reduce((a, b) => a > b ? a : b);
    final double minLng =
        positions.map((p) => p.longitude).reduce((a, b) => a < b ? a : b);
    final double maxLng =
        positions.map((p) => p.longitude).reduce((a, b) => a > b ? a : b);

    // 中心座標を計算
    final double centerLat = (minLat + maxLat) / 2;
    final double centerLng = (minLng + maxLng) / 2;

    // 適切なズームレベルを計算
    final double latDelta = maxLat - minLat;
    final double lngDelta = maxLng - minLng;
    final double maxDelta = math.max(latDelta, lngDelta);

    // ズームレベルの計算（大まかな目安）
    double zoomLevel = 15.0;
    if (maxDelta > 0.1) {
      zoomLevel = 10.0;
    } else if (maxDelta > 0.05) {
      zoomLevel = 12.0;
    } else if (maxDelta > 0.01) {
      zoomLevel = 14.0;
    } else if (maxDelta > 0.005) {
      zoomLevel = 15.0;
    } else {
      zoomLevel = 16.0;
    }

    // ポリラインを作成
    final polyline = gmaps.Polyline(
      polylineId: const gmaps.PolylineId('trajectory'),
      points:
          positions.map((p) => gmaps.LatLng(p.latitude, p.longitude)).toList(),
      color: context.appColors.strokeNormal,
      width: 4,
    );

    // 現在のスケールでキャンバスに収まるか
    final double extentMeters = _extentMetersOf(positions, groupId);
    final double canvasShortSide = _canvasShortSide;
    final TrajectoryFit fit = _fitOf(extentMeters);
    final bool unusable = fit != TrajectoryFit.usable;
    final String scaleLabel = CanvasScale.format(_scaleBarDistanceMeters);
    final String extentLabel = CanvasScale.formatApprox(extentMeters);
    final int canvasPercent = (CanvasScale.displayPixels(
                extentMeters, _scaleBarDistanceMeters) /
            canvasShortSide *
            100)
        .round();

    // 総距離を計算
    double totalDistance = 0.0;
    for (int i = 0; i < positions.length - 1; i++) {
      totalDistance += Geolocator.distanceBetween(
        positions[i].latitude,
        positions[i].longitude,
        positions[i + 1].latitude,
        positions[i + 1].longitude,
      );
    }

    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    // 今のスケールで使いにくい軌跡は、注意の色で知らせる
    final Color fitColor =
        unusable ? context.appColors.warning : colorScheme.onSurfaceVariant;

    showDialog(
      context: context,
      builder: (dialogContext) => Dialog(
        child: Container(
          width: MediaQuery.of(context).size.width * 0.9,
          height: MediaQuery.of(context).size.height * 0.5,
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 地図
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.medium),
                  child: gmaps.GoogleMap(
                    initialCameraPosition: gmaps.CameraPosition(
                      target: gmaps.LatLng(centerLat, centerLng),
                      zoom: zoomLevel,
                    ),
                    polylines: {polyline},
                    myLocationEnabled: false,
                    zoomControlsEnabled: false,
                    mapToolbarEnabled: false,
                    compassEnabled: false,
                    rotateGesturesEnabled: false,
                    scrollGesturesEnabled: false,
                    zoomGesturesEnabled: false,
                    tiltGesturesEnabled: false,
                    mapType: gmaps.MapType.normal,
                    onMapCreated: (controller) {
                      // 地図が作成されたらポリラインが見えるようにカメラを調整
                      Future.delayed(const Duration(milliseconds: 300), () {
                        if (positions.length >= 2) {
                          controller.moveCamera(
                            gmaps.CameraUpdate.newLatLngBounds(
                              gmaps.LatLngBounds(
                                southwest: gmaps.LatLng(
                                    minLat - 0.001, minLng - 0.001),
                                northeast: gmaps.LatLng(
                                    maxLat + 0.001, maxLng + 0.001),
                              ),
                              50, // padding
                            ),
                          );
                        }
                      });
                    },
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              // 情報表示
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // 総距離
                  Row(
                    children: [
                      Icon(Icons.straighten_rounded,
                          size: 20, color: colorScheme.onSurfaceVariant),
                      const SizedBox(width: AppSpacing.xs),
                      Text(
                        formatDistanceKm(totalDistance / 1000),
                        style: textTheme.bodyMedium
                            ?.copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                  // 記録日時
                  Row(
                    children: [
                      Icon(Icons.calendar_today_rounded,
                          size: 20, color: colorScheme.onSurfaceVariant),
                      const SizedBox(width: AppSpacing.xs),
                      Text(
                        date,
                        style: textTheme.bodyMedium
                            ?.copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              // 現在のスケールでキャンバスに置いたときの大きさ
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    unusable
                        ? Icons.warning_amber_rounded
                        : Icons.aspect_ratio_rounded,
                    size: 20,
                    color: fitColor,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      switch (fit) {
                        TrajectoryFit.tooLarge =>
                          'スケール $scaleLabel では大きすぎます'
                              '（差し渡し 約$extentLabel ／ '
                              'キャンバスの短辺 約${CanvasScale.formatApprox(canvasShortSide * _metersPerPixel)}）',
                        TrajectoryFit.tooSmall =>
                          'スケール $scaleLabel では小さすぎます'
                              '（差し渡し 約$extentLabel）',
                        TrajectoryFit.usable =>
                          'スケール $scaleLabel では、キャンバスの短辺の'
                              '約$canvasPercent%の大きさです'
                              '（差し渡し 約$extentLabel）',
                      },
                      style: textTheme.bodySmall?.copyWith(color: fitColor),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              // 閉じるボタン
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('閉じる'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class TransformablePolyline {
  List<Position> polyline;
  Offset position;
  double rotation;
  double lastRotation;
  double scale;
  double lastScale;
  String? groupId; // 軌跡のgroupIdを保存
  // キャンバスに配置した日時（スライドショーの「配置順」に使う）。
  // 軌跡の配列はレイヤー順で、選択するたびに最前面へ並び替わるため、
  // 配置した順は別に持っておく必要がある
  DateTime? placedAt;

  double minLat;
  double maxLat;
  double minLon;
  double maxLon;

  TransformablePolyline(this.polyline, this.position,
      {this.groupId, this.placedAt})
      : rotation = 0.0,
        lastRotation = 0.0,
        scale = 1.0, // デフォルト値を設定
        lastScale = 1.0,
        minLat =
            polyline.map((p) => p.latitude).reduce((a, b) => a < b ? a : b),
        maxLat =
            polyline.map((p) => p.latitude).reduce((a, b) => a > b ? a : b),
        minLon =
            polyline.map((p) => p.longitude).reduce((a, b) => a < b ? a : b),
        maxLon =
            polyline.map((p) => p.longitude).reduce((a, b) => a > b ? a : b);
}

/// ルート提案用スケッチの描画（始点＝現在地と、終点に印を付ける）
///
/// 色はキャンバスの上の色（作品の色）を受け取る
class _RouteSketchPainter extends CustomPainter {
  final List<List<Offset>> strokes;
  final Color lineColor;
  final Color startColor;
  final Color endColor;

  _RouteSketchPainter(
    this.strokes, {
    required this.lineColor,
    required this.startColor,
    required this.endColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 4.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    for (final stroke in strokes) {
      if (stroke.length < 2) continue;
      final path = Path()..moveTo(stroke.first.dx, stroke.first.dy);
      for (final p in stroke.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(path, linePaint);
    }

    final nonEmpty = strokes.where((s) => s.isNotEmpty);
    if (nonEmpty.isEmpty) return;
    canvas.drawCircle(nonEmpty.first.first, 7.0, Paint()..color = startColor);
    canvas.drawCircle(nonEmpty.last.last, 7.0, Paint()..color = endColor);
  }

  @override
  bool shouldRepaint(_RouteSketchPainter oldDelegate) => true;
}
