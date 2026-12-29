import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:intl/intl.dart';
import 'canvas_scale_widgets.dart';
import 'database_helper.dart';
import 'operation_log/creation_session_log.dart';
import 'operation_log/operation_log.dart';
import 'route_service.dart';
import 'theme/app_colors.dart';
import 'theme/app_spacing.dart';
import 'utils/canvas_scale.dart';
import 'utils/display_format.dart';
import 'widgets/size_reporter.dart';

class RouteGenerationScreen extends StatefulWidget {
  final LatLng startingPoint;
  final LatLng destination;
  final List<LatLng> tracedPath;

  /// 作品の制作のキャンバス（作品プレビューに出す軌跡と、縮尺）
  final Map<String, dynamic>? canvasData;

  /// 作品プレビューでルートを置く位置（キャンバスに対する 0.0〜1.0 の比率）
  /// 作品キャンバス上でスケッチした位置をそのまま再現するために使う
  final Offset? previewCenter;

  const RouteGenerationScreen({
    super.key,
    required this.startingPoint,
    required this.destination,
    required this.tracedPath,
    this.canvasData,
    this.previewCenter,
  });

  @override
  State<RouteGenerationScreen> createState() => _RouteGenerationScreenState();
}

class _RouteGenerationScreenState extends State<RouteGenerationScreen> {
  GoogleMapController? _mapController;
  final DatabaseHelper _dbHelper = DatabaseHelper();

  // ルート候補（形の一致度が高い順）と選択中の候補
  List<RouteCandidate> _candidates = [];
  int _selectedIndex = 0;
  bool _isLoading = true;
  // 保存済みの候補（index → 保存名）
  final Map<int, String> _savedRouteNames = {};
  bool _showSketch = false;

  // 操作の記録（運用評価の分析に使う）。この画面で作ったルート提案の ID。
  // ルートの結果の metadata に入れて記録の画面に運び、記録した軌跡と結びつける
  final String _routeSuggestionId = OperationLog.newId();
  // 保存した候補の、保存したルートの ID（index → 端末内のデータベースの ID）
  final Map<int, int> _savedRouteIds = {};
  // 「このルートで歩く」を選んだか（選ばずに閉じたことを記録するため）
  bool _walkChosen = false;

  RouteCandidate? get _selectedCandidate =>
      _candidates.isEmpty ? null : _candidates[_selectedIndex];
  List<LatLng>? get _generatedRoute => _selectedCandidate?.route;
  bool get _isSaved => _savedRouteNames.containsKey(_selectedIndex);
  String? get _savedRouteName => _savedRouteNames[_selectedIndex];

  // 作品キャンバスプレビュー表示フラグ
  bool _showPreview = false;

  /// 地図と作品プレビューに重ねる、下のパネルの高さ
  /// ルートがパネルに隠れないよう、地図の余白とプレビューのキャンバスの高さに使う
  double _bottomPanelHeight = 0;

  // ─── スケール（プレビューするキャンバスの縮尺に合わせる。この画面では変更できない） ───
  static const double _trajectorySize = 100.0;

  /// 作品の制作のキャンバスの縮尺（プレビューで同じ縮尺にするため引き継ぐ）
  double get _scaleBarDistanceMeters {
    final scale = (widget.canvasData?['scaleBarDistance'] as num?)?.toDouble();
    return scale != null && scale > 0 ? scale : CanvasScale.defaultDistance;
  }

  @override
  void initState() {
    super.initState();
    _generateRoute();
  }

  @override
  void dispose() {
    // 操作の記録: 歩くルートを選ばずに閉じた
    if (!_walkChosen) {
      _logSuggestion(OperationEvent.routeSuggestionClosed,
          {'savedCount': _savedRouteIds.length});
    }
    super.dispose();
  }

  /// 操作の記録（ルート提案の ID を付け、開いている制作の回の中に残す。
  /// 回を開いていないときは残さない）。ルートの座標と名前は入れない
  void _logSuggestion(String type, [Map<String, Object?> fields = const {}]) {
    CreationSessionLog.current
        ?.log(type, {...fields, 'routeSuggestionId': _routeSuggestionId});
  }

  Future<void> _generateRoute() async {
    try {
      print('📍 スケッチからルート候補を生成中...');
      final candidates = await RouteService.generateSketchRouteCandidates(
        designPath: widget.tracedPath,
      );

      _logSuggestion(
        candidates.isEmpty
            ? OperationEvent.routeSuggestionFailed
            : OperationEvent.routeSuggested,
        candidates.isEmpty
            ? {'reason': 'noRoute'}
            : {
                'candidateCount': candidates.length,
                'candidateDistancesM': [for (final c in candidates) c.distance],
                'candidateShapeScores': [
                  for (final c in candidates) c.shapeScore
                ],
                'candidateRotationDegrees': [
                  for (final c in candidates) c.rotationDegrees
                ],
              },
      );
      if (!mounted) return;
      setState(() {
        _candidates = candidates;
        _isLoading = false;
      });
      if (candidates.isEmpty) {
        _showGenerationError();
        return;
      }
      _fitCameraToRoute();
    } catch (e) {
      print('❌ ルート生成エラー: $e');
      _logSuggestion(OperationEvent.routeSuggestionFailed, {'reason': 'error'});
      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
      _showGenerationError();
    }
  }

  /// ルートを作れなかったことを伝える（通信の失敗か、道に沿わせられない形のことが多い）
  void _showGenerationError() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('ルートを作れませんでした。通信環境を確かめるか、スケッチを描き直して、もう一度お試しください。'),
      ),
    );
  }

  // ─── スケールバー関連 ─────────────────────────────────────

  /// ルートの実世界最大寸法（メートル）を計算
  double _computeRouteExtentMeters(List<LatLng> route) {
    final lats = route.map((p) => p.latitude);
    final lons = route.map((p) => p.longitude);
    final minLat = lats.reduce(math.min);
    final maxLat = lats.reduce(math.max);
    final minLon = lons.reduce(math.min);
    final maxLon = lons.reduce(math.max);
    final meanLat = (minLat + maxLat) / 2.0;
    final latExtent = (maxLat - minLat) * 111320.0;
    final lonExtent =
        (maxLon - minLon) * 111320.0 * math.cos(meanLat * math.pi / 180.0);
    return math.max(latExtent, lonExtent);
  }

  /// スケールバー設定に基づくルートの表示スケール係数
  double _computeRouteScale(List<LatLng> route) {
    final extentMeters = _computeRouteExtentMeters(route);
    if (extentMeters <= 0) return 1.0;
    final metersPerPixel = CanvasScale.metersPerPixel(_scaleBarDistanceMeters);
    return extentMeters / (metersPerPixel * _trajectorySize * 0.8);
  }

  /// 候補を選択する
  void _selectCandidate(int index) {
    setState(() => _selectedIndex = index);
  }

  /// 全候補が収まるようにカメラを移動
  Future<void> _fitCameraToRoute() async {
    final controller = _mapController;
    final route = _candidates.expand((c) => c.route).toList();
    if (!mounted || controller == null || route.length < 2) return;
    final lats = route.map((p) => p.latitude);
    final lons = route.map((p) => p.longitude);
    final bounds = LatLngBounds(
      southwest: LatLng(lats.reduce(math.min), lons.reduce(math.min)),
      northeast: LatLng(lats.reduce(math.max), lons.reduce(math.max)),
    );
    try {
      // 地図の余白（下のパネルの分）を除いた範囲に収める
      await controller.animateCamera(CameraUpdate.newLatLngBounds(bounds, 60));
    } catch (e) {
      // 地図のレイアウト前だと失敗することがある（初期位置のまま表示）
      print('⚠️ カメラ移動に失敗: $e');
    }
  }

  Map<String, dynamic> _buildRouteMetadata() {
    final savedRouteId = _savedRouteIds[_selectedIndex];
    return {
      'distance': RouteService.calculatePathDistance(_generatedRoute!),
      if (_savedRouteName != null) 'name': _savedRouteName,
      // 記録する軌跡に付け、操作の記録（ルート提案・ルートの保存）と結びつける ID
      'routeSuggestionId': _routeSuggestionId,
      if (savedRouteId != null) 'savedRouteId': savedRouteId,
    };
  }

  void _startWalkingWithRoute() {
    final route = _generatedRoute;
    // ボタンはルートがあるときだけ押せる
    if (route == null) return;

    final metadata = _buildRouteMetadata();
    _walkChosen = true;
    _logSuggestion(OperationEvent.routeWalkChosen, {
      'candidateIndex': _selectedIndex,
      'distanceM': metadata['distance'],
      'savedRouteId': metadata['savedRouteId'],
    });
    Navigator.pop(context, {
      'routePath': route,
      'metadata': metadata,
    });
  }

  /// ルートに名前を付けて保存（軌跡の記録画面のルート選択から呼び出せる）
  Future<void> _saveRoute() async {
    final route = _generatedRoute;
    if (route == null) return;
    // 保存の途中で候補を切り替えても、保存した候補に印を付ける
    final index = _selectedIndex;

    final controller = TextEditingController(
      text: 'ルート ${DateFormat('yyyy/MM/dd HH:mm').format(DateTime.now())}',
    );
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('ルートを保存'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'ルート名'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('キャンセル'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    // ダイアログの閉じるアニメーション中も参照されるため controller は dispose しない
    if (name == null) return;

    final routeName = name.trim().isEmpty ? '名称未設定のルート' : name.trim();
    try {
      final distance = RouteService.calculatePathDistance(route);
      final savedRouteId = await _dbHelper.insertSavedRoute(
        name: routeName,
        distance: distance,
        points: route
            .map((p) => {'latitude': p.latitude, 'longitude': p.longitude})
            .toList(),
      );
      // 操作の記録: ルートを保存した（保存したルートの ID と結びつける。名前は入れない）
      _savedRouteIds[index] = savedRouteId;
      _logSuggestion(OperationEvent.routeSaved, {
        'candidateIndex': index,
        'savedRouteId': savedRouteId,
        'distanceM': distance,
      });
      if (!mounted) return;
      setState(() {
        _savedRouteNames[index] = routeName;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('「$routeName」を保存しました')),
      );
    } catch (e) {
      debugPrint('❌ ルートの保存に失敗: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ルートを保存できませんでした。もう一度お試しください。')),
      );
    }
  }

  /// 下のパネル（候補の選択 + 保存・このルートで歩く）
  ///
  /// 地図と作品プレビューの上に重ねる。高さを測り、ルートがパネルに隠れないようにする
  Widget _buildBottomPanel() {
    final colorScheme = Theme.of(context).colorScheme;
    final hasRoute = _generatedRoute != null;
    final buttonStyle = FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(48),
      // 2 つ並べると幅が狭いため、左右の余白を詰めて文字を 1 行に収める
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
      // 押せないときの塗りは標準だと半透明で、下の地図が透けて読みにくいため、
      // 面の色に重ねた色（不透明）にする
      disabledBackgroundColor: Color.alphaBlend(
        colorScheme.onSurface.withValues(alpha: 0.12),
        colorScheme.surface,
      ),
    );

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: SizeReporter(
        onSizeChanged: (size) {
          if (!mounted || size.height == _bottomPanelHeight) return;
          setState(() => _bottomPanelHeight = size.height);
        },
        // ホームインジケーターの部分には置かない
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_candidates.length > 1) ...[
                  _buildCandidateSelector(),
                  const SizedBox(height: AppSpacing.sm),
                ],
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: hasRoute && !_isSaved ? _saveRoute : null,
                        icon: Icon(_isSaved
                            ? Icons.check_rounded
                            : Icons.bookmark_add_rounded),
                        label: Text(_isSaved ? '保存済み' : 'ルートを保存'),
                        style: buttonStyle,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: hasRoute ? _startWalkingWithRoute : null,
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('このルートで歩く'),
                        style: buttonStyle,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// ルート候補の切り替えカード（形の一致度が高い順）
  Widget _buildCandidateSelector() {
    // 文字を大きくして 1 枚だけ折り返しても、カードの高さをそろえる
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (int i = 0; i < _candidates.length; i++) ...[
            if (i > 0) const SizedBox(width: AppSpacing.sm),
            Expanded(child: _buildCandidateCard(i)),
          ],
        ],
      ),
    );
  }

  Widget _buildCandidateCard(int index) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final candidate = _candidates[index];
    final isSelected = index == _selectedIndex;
    final isSaved = _savedRouteNames.containsKey(index);
    final foreground =
        isSelected ? colorScheme.onPrimaryContainer : colorScheme.onSurface;
    final borderRadius = BorderRadius.circular(AppRadius.medium);

    return Semantics(
      container: true,
      button: true,
      selected: isSelected,
      child: AnimatedContainer(
        // 小さな変化なので 200ms。「動きを減らす」の設定では動かさない
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : Durations.short4,
        decoration: BoxDecoration(
          // 選んでいる候補は primaryContainer にし、色だけに頼らないよう枠線でも示す
          color: isSelected
              ? colorScheme.primaryContainer
              : colorScheme.surfaceContainerLow,
          borderRadius: borderRadius,
          border: Border.all(
            color: isSelected
                ? colorScheme.primary
                : colorScheme.surfaceContainerLow,
            width: 2,
          ),
          // 地図の上に浮かせる（Card と同じ影 1）
          boxShadow: kElevationToShadow[1],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: borderRadius,
            onTap: () => _selectCandidate(index),
            child: Padding(
              // 3 枚並ぶため、カードの内側の余白を詰める
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          '候補 ${index + 1}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              textTheme.labelLarge?.copyWith(color: foreground),
                        ),
                      ),
                      if (isSaved) ...[
                        const SizedBox(width: AppSpacing.xs),
                        Icon(
                          Icons.bookmark_rounded,
                          size: 20,
                          semanticLabel: '保存済み',
                          color: isSelected
                              ? colorScheme.onPrimaryContainer
                              : colorScheme.primary,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    candidate.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.bodySmall?.copyWith(
                      color: isSelected
                          ? colorScheme.onPrimaryContainer
                          : colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    formatDistanceKm(candidate.distance / 1000),
                    style: textTheme.titleMedium?.copyWith(
                      color: foreground,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasRoute = !_isLoading && _generatedRoute != null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('ルート提案'),
        actions: [
          if (hasRoute) ...[
            // スケッチを重ねて出す（地図のときだけ）
            if (!_showPreview)
              IconButton(
                isSelected: _showSketch,
                icon: const Icon(Icons.visibility_off_rounded),
                selectedIcon: const Icon(Icons.visibility_rounded),
                tooltip: _showSketch ? 'スケッチを非表示にする' : 'スケッチを表示する',
                onPressed: () => setState(() => _showSketch = !_showSketch),
              ),
            // 地図と作品プレビューの切り替え
            IconButton(
              isSelected: _showPreview,
              icon: const Icon(Icons.art_track_rounded),
              selectedIcon: const Icon(Icons.map_rounded),
              tooltip: _showPreview ? '地図に戻る' : '作品プレビューを表示する',
              onPressed: () => setState(() => _showPreview = !_showPreview),
            ),
          ],
        ],
      ),
      body: _isLoading
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator.adaptive(),
                  SizedBox(height: AppSpacing.lg),
                  Text('ルートの候補を探しています…'),
                ],
              ),
            )
          : Stack(
              children: [
                if (_showPreview)
                  _buildArtworkPreview()
                else
                  Positioned.fill(child: _buildMapView()),
                // 下部: 候補の選択と、保存・歩く開始ボタン
                _buildBottomPanel(),
              ],
            ),
    );
  }

  // ─── 地図ビュー ──────────────────────────────────────────

  Widget _buildMapView() {
    return GoogleMap(
      initialCameraPosition: CameraPosition(
        target: widget.startingPoint,
        zoom: 15,
      ),
      onMapCreated: (controller) {
        _mapController = controller;
        // 地図のレイアウト完了を待ってからルート全体に合わせる
        Future.delayed(const Duration(milliseconds: 300), _fitCameraToRoute);
      },
      // ルートが下のパネルに隠れないよう、パネルの高さだけ余白を空ける
      // （Google のロゴもパネルの上に出る）
      padding: EdgeInsets.only(bottom: _bottomPanelHeight),
      polylines: _buildPolylines(),
      markers: _buildMarkers(),
      // 現在地の表示は記録の画面だけで使う。現在地は出発地のピンで分かる
      myLocationEnabled: false,
      myLocationButtonEnabled: false,
    );
  }

  // ─── 作品キャンバスプレビュー ─────────────────────────────

  /// 作品の制作のキャンバスに、選んでいる候補を重ねて見せる
  ///
  /// ルートは、スケッチを描いた位置と向き・キャンバスの縮尺で置く（ここでは動かせない）
  Widget _buildArtworkPreview() {
    final appColors = context.appColors;
    final route = _generatedRoute!;
    final displaySize = _trajectorySize * _computeRouteScale(route);
    // 回転した候補は、スケッチと同じ向きに戻して表示する
    // （地図上の反時計回り＝画面上で時計回りに戻す）
    final rotation = _selectedCandidate!.rotationDegrees * math.pi / 180.0;
    final canvasTrajectories = (widget.canvasData?['trajectories'] as List?)
            ?.cast<Map<String, dynamic>>() ??
        [];
    final center = widget.previewCenter ?? const Offset(0.5, 0.5);

    return Positioned(
      left: 0,
      top: 0,
      right: 0,
      // キャンバスは下のパネルの上まで（ルートや軌跡がパネルに隠れないように）
      bottom: _bottomPanelHeight,
      child: ColoredBox(
        color: appColors.canvasBackground,
        child: LayoutBuilder(builder: (context, constraints) {
          final position = Offset(constraints.maxWidth * center.dx,
              constraints.maxHeight * center.dy);
          return Stack(
            children: [
              // 作品の制作のキャンバスにある軌跡
              if (canvasTrajectories.isNotEmpty)
                Positioned.fill(
                  child: CustomPaint(
                    painter: DraftCanvasOverlayPainter(
                      trajectories: canvasTrajectories,
                      color: appColors.strokeNormal.withValues(alpha: 0.6),
                    ),
                  ),
                ),

              // 選んでいる候補のルート
              Positioned(
                left: position.dx - displaySize / 2,
                top: position.dy - displaySize / 2,
                width: displaySize,
                height: displaySize,
                child: Transform.rotate(
                  angle: rotation,
                  child: CustomPaint(
                    painter: RoutePreviewPainter(
                      route: route,
                      color: appColors.suggestedRoute,
                      startColor: appColors.routeSketchStart,
                      endColor: appColors.routeSketchEnd,
                    ),
                  ),
                ),
              ),

              // スケールバー（左上。作品の制作のキャンバスと同じ）
              Positioned(
                top: AppSpacing.sm,
                left: AppSpacing.sm,
                child: CanvasScaleBar(distanceMeters: _scaleBarDistanceMeters),
              ),
            ],
          );
        }),
      ),
    );
  }

  // ─── Polylines / Markers ─────────────────────────────────

  Set<Polyline> _buildPolylines() {
    final appColors = context.appColors;
    final polylines = <Polyline>{};

    // 選んでいる候補を太く、ほかの候補は同じ色を薄く細く表示（タップで切り替え）
    for (int i = 0; i < _candidates.length; i++) {
      final isSelected = i == _selectedIndex;
      polylines.add(Polyline(
        polylineId: PolylineId('candidate_$i'),
        points: _candidates[i].route,
        color: isSelected
            ? appColors.suggestedRoute
            : appColors.suggestedRoute.withValues(alpha: 0.5),
        width: isSelected ? 6 : 4,
        zIndex: isSelected ? 1 : 0,
        geodesic: true,
        consumeTapEvents: true,
        onTap: () => _selectCandidate(i),
      ));
    }

    // スケッチ（キャンバスで描いた線と同じ色を薄く）
    if (_showSketch && _selectedCandidate != null) {
      polylines.add(Polyline(
        polylineId: const PolylineId('sketch_route'),
        points: _selectedCandidate!.targetPath,
        color: appColors.routeSketch.withValues(alpha: 0.5),
        width: 3,
        zIndex: -1,
      ));
    }

    return polylines;
  }

  Set<Marker> _buildMarkers() {
    final appColors = context.appColors;
    return {
      Marker(
        markerId: const MarkerId('starting_point'),
        position: widget.startingPoint,
        infoWindow: const InfoWindow(title: '出発地（現在地）'),
        // ピンは色合い（hue）だけ指定できるため、スケッチの始点・終点の色から取る
        icon: BitmapDescriptor.defaultMarkerWithHue(
            HSVColor.fromColor(appColors.routeSketchStart).hue),
      ),
      Marker(
        markerId: const MarkerId('destination'),
        position: _generatedRoute?.last ?? widget.destination,
        infoWindow: const InfoWindow(title: '目的地'),
        icon: BitmapDescriptor.defaultMarkerWithHue(
            HSVColor.fromColor(appColors.routeSketchEnd).hue),
      ),
    };
  }
}

// ─── ルートプレビュー用 Painter ───────────────────────────────
// PolylinePainter と同じ Web Mercator 射影を LatLng で直接使う

class RoutePreviewPainter extends CustomPainter {
  final List<LatLng> route;

  /// 線の色と、始点・終点の印の色
  final Color color;
  final Color startColor;
  final Color endColor;

  RoutePreviewPainter({
    required this.route,
    required this.color,
    required this.startColor,
    required this.endColor,
  });

  static double _latToMercatorY(double lat) {
    final rad = lat * math.pi / 180.0;
    return math.log(math.tan(math.pi / 4.0 + rad / 2.0));
  }

  static double _lonToMercatorX(double lon) => lon * math.pi / 180.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (route.length < 2) return;

    final coords = route
        .map((p) =>
            MapEntry(_lonToMercatorX(p.longitude), _latToMercatorY(p.latitude)))
        .toList();

    final minX = coords.map((c) => c.key).reduce(math.min);
    final maxX = coords.map((c) => c.key).reduce(math.max);
    final minY = coords.map((c) => c.value).reduce(math.min);
    final maxY = coords.map((c) => c.value).reduce(math.max);

    final xRange = (maxX - minX) > 0 ? maxX - minX : 0.001;
    final yRange = (maxY - minY) > 0 ? maxY - minY : 0.001;

    const padding = 0.1;
    final mercatorAspect = xRange / yRange;
    final canvasAspect = size.width / size.height;

    double scaleX, scaleY;
    if (mercatorAspect > canvasAspect) {
      scaleX = size.width * (1 - padding * 2);
      scaleY = scaleX / mercatorAspect;
    } else {
      scaleY = size.height * (1 - padding * 2);
      scaleX = scaleY * mercatorAspect;
    }

    final offsetX = (size.width - scaleX) / 2;
    final offsetY = (size.height - scaleY) / 2;

    final pixels = coords.map((c) {
      final nx = (c.key - minX) / xRange;
      final ny = (c.value - minY) / yRange;
      return Offset(
        nx * scaleX + offsetX,
        size.height - (ny * scaleY + offsetY),
      );
    }).toList();

    final paint = Paint()
      ..color = color
      ..strokeWidth = 3.0
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path()..moveTo(pixels.first.dx, pixels.first.dy);
    for (final pt in pixels.skip(1)) {
      path.lineTo(pt.dx, pt.dy);
    }
    canvas.drawPath(path, paint);

    // 始点・終点
    canvas.drawCircle(pixels.first, 4.0, Paint()..color = startColor);
    canvas.drawCircle(pixels.last, 4.0, Paint()..color = endColor);
  }

  @override
  bool shouldRepaint(RoutePreviewPainter oldDelegate) =>
      route != oldDelegate.route ||
      color != oldDelegate.color ||
      startColor != oldDelegate.startColor ||
      endColor != oldDelegate.endColor;
}

// ─── 下書きキャンバスオーバーレイ用 Painter ───────────────────────
// 下書きに保存された軌跡をキャンバス上の正規化位置に描画する

class DraftCanvasOverlayPainter extends CustomPainter {
  final List<Map<String, dynamic>> trajectories;
  static const double _trajectorySize = 100.0;

  /// 線の色と太さ（縮小して描くサムネイルでは、見やすいように太さを指定する）
  final Color color;
  final double strokeWidth;

  DraftCanvasOverlayPainter({
    required this.trajectories,
    required this.color,
    this.strokeWidth = 2.0,
  });

  static double _latToMercatorY(double lat) {
    final rad = lat * math.pi / 180.0;
    return math.log(math.tan(math.pi / 4.0 + rad / 2.0));
  }

  static double _lonToMercatorX(double lon) => lon * math.pi / 180.0;

  @override
  void paint(Canvas canvas, Size size) {
    for (final traj in trajectories) {
      final positions = (traj['positions'] as List<dynamic>?) ?? [];
      if (positions.length < 2) continue;

      final normX = (traj['position']?['dx'] as num?)?.toDouble() ?? 0.5;
      final normY = (traj['position']?['dy'] as num?)?.toDouble() ?? 0.5;
      final scale = (traj['scale'] as num?)?.toDouble() ?? 1.0;
      final rotation = (traj['rotation'] as num?)?.toDouble() ?? 0.0;

      final coords = positions
          .map((p) => MapEntry(
                _lonToMercatorX((p['longitude'] as num).toDouble()),
                _latToMercatorY((p['latitude'] as num).toDouble()),
              ))
          .toList();

      final minX = coords.map((c) => c.key).reduce(math.min);
      final maxX = coords.map((c) => c.key).reduce(math.max);
      final minY = coords.map((c) => c.value).reduce(math.min);
      final maxY = coords.map((c) => c.value).reduce(math.max);

      final xRange = (maxX - minX) > 0 ? maxX - minX : 0.001;
      final yRange = (maxY - minY) > 0 ? maxY - minY : 0.001;

      const padding = 0.1;
      final mercatorAspect = xRange / yRange;

      double scaleX, scaleY;
      if (mercatorAspect > 1.0) {
        scaleX = _trajectorySize * (1 - padding * 2);
        scaleY = scaleX / mercatorAspect;
      } else {
        scaleY = _trajectorySize * (1 - padding * 2);
        scaleX = scaleY * mercatorAspect;
      }

      final drawOffsetX = (_trajectorySize - scaleX) / 2;
      final drawOffsetY = (_trajectorySize - scaleY) / 2;

      final pixels = coords.map((c) {
        final nx = (c.key - minX) / xRange;
        final ny = (c.value - minY) / yRange;
        return Offset(
          nx * scaleX + drawOffsetX,
          _trajectorySize - (ny * scaleY + drawOffsetY),
        );
      }).toList();

      canvas.save();
      canvas.translate(normX * size.width, normY * size.height);
      canvas.rotate(rotation);
      canvas.scale(scale, scale);
      canvas.translate(-_trajectorySize / 2, -_trajectorySize / 2);

      final paint = Paint()
        ..color = color
        ..strokeWidth = strokeWidth / scale
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

      final path = Path()..moveTo(pixels.first.dx, pixels.first.dy);
      for (final pt in pixels.skip(1)) {
        path.lineTo(pt.dx, pt.dy);
      }
      canvas.drawPath(path, paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(DraftCanvasOverlayPainter oldDelegate) => true;
}
