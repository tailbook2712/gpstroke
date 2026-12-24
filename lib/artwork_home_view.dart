import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';

import 'artwork.dart' show Stroke;
import 'canvas_scale_widgets.dart';
import 'draft_store.dart';
import 'route_generation_screen.dart' show DraftCanvasOverlayPainter;
import 'theme/app_colors.dart';
import 'theme/app_spacing.dart';
import 'utils/canvas_scale.dart';
import 'widgets/adaptive_dialog_action.dart';

/// 作品制作のホーム（キャンバスに入る前の画面）
///
/// 上段で新しいキャンバスのスケールを選び、下段に途中保存した下書きを並べる。
/// スケールは制作を始めると変更できないため（#132）、数値を変えると、手持ちの軌跡が
/// キャンバス上でどの大きさになるかがカードの図に反映されるようにする。
class ArtworkHomeView extends StatefulWidget {
  /// 手持ちの（まだ作品に使っていない）軌跡
  final List<List<Position>> trajectories;

  /// 制作キャンバスの大きさ（論理ピクセル）
  final Size canvasSize;

  /// 途中保存した下書き（読み込み中は null）
  final List<Map<String, dynamic>>? drafts;

  /// スケールを決めて新しいキャンバスを作るとき
  final ValueChanged<double> onCreate;

  /// 下書きを開くとき
  final ValueChanged<Map<String, dynamic>> onOpenDraft;

  /// 下書きを削除するとき（null の場合は削除ボタンを出さない）
  final ValueChanged<Map<String, dynamic>>? onDeleteDraft;

  /// 下書きのストロークが参照する軌跡の座標（サムネイルを描くため。見つからなければ null）
  final List<Position>? Function(String trajectoryId)? pointsOf;

  /// 作品の作り方のチュートリアルを勧めるカードを出すか（初めて開いたとき。#189）
  final bool showTutorialCard;

  /// カードの「試す」（チュートリアルを開く）
  final VoidCallback? onStartTutorial;

  /// カードの「閉じる」
  final VoidCallback? onDismissTutorialCard;

  const ArtworkHomeView({
    super.key,
    required this.trajectories,
    required this.canvasSize,
    required this.drafts,
    required this.onCreate,
    required this.onOpenDraft,
    this.onDeleteDraft,
    this.pointsOf,
    this.showTutorialCard = false,
    this.onStartTutorial,
    this.onDismissTutorialCard,
  });

  @override
  State<ArtworkHomeView> createState() => _ArtworkHomeViewState();
}

class _ArtworkHomeViewState extends State<ArtworkHomeView> {
  static const double _sidePadding = AppSpacing.lg;

  List<double> _extents = const [];
  List<Position>? _typicalTrajectory;
  double? _typicalExtent;
  double? _recommended;
  double _selected = CanvasScale.defaultDistance;
  bool _userSelected = false;

  double get _canvasHeight => widget.canvasSize.height > 0
      ? widget.canvasSize.height
      : widget.canvasSize.width;

  double get _canvasShortSide =>
      math.min(widget.canvasSize.width, _canvasHeight);

  @override
  void initState() {
    super.initState();
    _recompute();
  }

  @override
  void didUpdateWidget(ArtworkHomeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.trajectories, widget.trajectories) ||
        oldWidget.canvasSize != widget.canvasSize) {
      _recompute();
    }
  }

  void _recompute() {
    final entries = <MapEntry<double, List<Position>>>[];
    for (final positions in widget.trajectories) {
      final extent = trajectoryExtentMeters(positions);
      if (extent > 0) entries.add(MapEntry(extent, positions));
    }
    entries.sort((a, b) => a.key.compareTo(b.key));

    _extents = entries.map((e) => e.key).toList();
    if (entries.isEmpty) {
      _typicalTrajectory = null;
      _typicalExtent = null;
    } else {
      // 中央値にあたる軌跡を「標準的な軌跡」としてカードの図に使う
      final typical = entries[entries.length ~/ 2];
      _typicalExtent = typical.key;
      _typicalTrajectory = typical.value;
    }

    _recommended = CanvasScale.recommend(_extents, _canvasShortSide);
    if (!_userSelected) {
      _selected = _recommended ?? CanvasScale.defaultDistance;
    }
  }

  void _select(double scale) {
    setState(() {
      _selected = scale;
      _userSelected = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final drafts = widget.drafts;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return SafeArea(
      top: false,
      child: CustomScrollView(
        slivers: [
          if (widget.showTutorialCard)
            SliverToBoxAdapter(child: _buildTutorialCard()),
          SliverToBoxAdapter(child: _buildNewCanvasSection()),
          const SliverToBoxAdapter(child: Divider(height: 1)),
          SliverToBoxAdapter(child: _buildDraftsHeader(drafts)),
          if (drafts == null)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(AppSpacing.xl),
                child: Center(child: CircularProgressIndicator.adaptive()),
              ),
            )
          else if (drafts.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                    _sidePadding, AppSpacing.xs, _sidePadding, AppSpacing.xl),
                child: Text(
                  'まだ下書きはありません。\n'
                  '制作中にメニューから「下書き保存」をすると、ここに並びます。',
                  style: textTheme.bodyMedium
                      ?.copyWith(color: colorScheme.onSurfaceVariant),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                  _sidePadding, 0, _sidePadding, AppSpacing.lg),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 220,
                  mainAxisExtent: 232,
                  crossAxisSpacing: AppSpacing.md,
                  mainAxisSpacing: AppSpacing.md,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) => _buildDraftCard(drafts[index]),
                  childCount: drafts.length,
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ─── チュートリアルを勧めるカード（#189） ───────────────

  /// 「新しく作る」の上に出すカード。「試す」でも「閉じる」でも、次からは出さない
  /// （チュートリアルは AppBar の右上からいつでも開ける）
  Widget _buildTutorialCard() {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          _sidePadding, _sidePadding, _sidePadding, 0),
      child: Card.filled(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, AppSpacing.sm),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('はじめての方へ', style: textTheme.titleSmall),
              const SizedBox(height: AppSpacing.xs),
              // 1 行に収める（狭い画面や大きな文字では、収まるように縮める）
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  '練習用の軌跡で作品の作り方を体験してみましょう',
                  maxLines: 1,
                  style: textTheme.bodyMedium
                      ?.copyWith(color: colorScheme.onSurfaceVariant),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: widget.onDismissTutorialCard,
                    child: const Text('閉じる'),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  FilledButton.tonal(
                    onPressed: widget.onStartTutorial,
                    child: const Text('試す'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ─── 新しいキャンバス ─────────────────────────────

  Widget _buildNewCanvasSection() {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.all(_sidePadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('新しく作る', style: textTheme.titleLarge),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'スケールは制作を始めると変更できません',
            style: textTheme.bodySmall
                ?.copyWith(color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.md),
          _buildCanvasCard(),
          const SizedBox(height: AppSpacing.md),
          // この画面の主な操作（幅いっぱい・高さ 48）
          FilledButton(
            onPressed: () => widget.onCreate(_selected),
            style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48)),
            child: Text('${CanvasScale.format(_selected)} で制作を始める'),
          ),
        ],
      ),
    );
  }

  /// 新しいキャンバスのカード
  ///
  /// スケールの数値を変えると、キャンバスの縮小図に描いた軌跡の大きさが変わる
  Widget _buildCanvasCard() {
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        // 下はスライダーの行が自分の余白を持つので、狭くする
        padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, AppSpacing.xs),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _buildCanvasPreview(),
                const SizedBox(width: AppSpacing.md),
                Expanded(child: _buildScaleSummary()),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            _buildScaleControl(),
          ],
        ),
      ),
    );
  }

  /// キャンバスの縮小図（標準的な軌跡を、選択中のスケールでの実寸比で描く）
  Widget _buildCanvasPreview() {
    const maxFrameWidth = 110.0;
    const maxFrameHeight = 150.0;
    final canvas = widget.canvasSize;
    // k = キャンバスの縮小率
    final k =
        math.min(maxFrameWidth / canvas.width, maxFrameHeight / _canvasHeight);

    Widget? trajectory;
    final positions = _typicalTrajectory;
    if (positions != null && _typicalExtent != null) {
      trajectory = ScaledTrajectory(
        positions: positions,
        boxSide: CanvasScale.boxPixels(_typicalExtent!, _selected) * k,
      );
    }

    final appColors = context.appColors;
    final inkSide = BorderSide(color: appColors.canvasInk);
    return Container(
      width: canvas.width * k,
      height: _canvasHeight * k,
      decoration: BoxDecoration(
        color: appColors.canvasBackground,
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: ClipRect(
        child: Stack(
          children: [
            if (trajectory != null) Positioned.fill(child: trajectory),
            // 縮小図上のスケールバー
            Positioned(
              left: AppSpacing.xs,
              bottom: AppSpacing.xs,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: CanvasScale.barPixelLength * k,
                    height: 4,
                    decoration: BoxDecoration(
                      border:
                          Border(left: inkSide, right: inkSide, bottom: inkSide),
                    ),
                  ),
                  Text(
                    CanvasScale.format(_selected),
                    style: Theme.of(context)
                        .textTheme
                        .labelSmall
                        ?.copyWith(color: appColors.canvasInk),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 選択中のスケールの数値と、そのスケールで使える軌跡の本数
  Widget _buildScaleSummary() {
    final metersPerPixel = CanvasScale.metersPerPixel(_selected);
    final total = _extents.length;
    final counts =
        CanvasScale.countByFit(_extents, _selected, _canvasShortSide);
    final usable = counts[TrajectoryFit.usable]!;
    final tooLarge = counts[TrajectoryFit.tooLarge]!;
    final tooSmall = counts[TrajectoryFit.tooSmall]!;
    final textTheme = Theme.of(context).textTheme;
    final hintStyle = textTheme.bodySmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // 大きく見せる数値。文字を大きくしても収まるよう、はみ出すときは縮める
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            CanvasScale.format(_selected),
            style: textTheme.displaySmall,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        // おすすめのスケールを選んでいるときだけ目印を出す
        // （表示の有無でレイアウトが動かないよう、場所は確保しておく）
        SizedBox(
          height: 24,
          child: _selected == _recommended
              ? Align(
                  alignment: Alignment.centerLeft,
                  child: _buildRecommendedChip(),
                )
              : null,
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          '全体 約'
          '${CanvasScale.formatApprox(widget.canvasSize.width * metersPerPixel)}'
          ' × 約'
          '${CanvasScale.formatApprox(_canvasHeight * metersPerPixel)}',
          style: hintStyle,
        ),
        const SizedBox(height: AppSpacing.xs),
        if (total == 0)
          Text('軌跡はまだありません', style: hintStyle)
        else ...[
          Text(
            '使える軌跡 $usable / $total 本',
            style: textTheme.titleSmall?.copyWith(
              color: _usableColor(usable, total),
              // 本数が変わっても桁がそろうよう、等幅の数字にする
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (usable < total)
            Text(
              [
                if (tooLarge > 0) '大きすぎ $tooLarge 本',
                if (tooSmall > 0) '小さすぎ $tooSmall 本',
              ].join('・'),
              style: hintStyle,
            ),
        ],
      ],
    );
  }

  /// 使える軌跡の本数の色（すべて使える：success、1 本も使えない：error、一部：warning）
  Color _usableColor(int usable, int total) {
    if (usable == total) return context.appColors.success;
    if (usable == 0) return Theme.of(context).colorScheme.error;
    return context.appColors.warning;
  }

  /// スケールの数値を変える操作（スライダーと、1段階ずつの − ＋）
  Widget _buildScaleControl() {
    const options = CanvasScale.options;
    final index = options.indexOf(_selected);

    return Row(
      children: [
        IconButton(
          tooltip: 'スケールを小さくする',
          icon: const Icon(Icons.remove_rounded),
          onPressed: index > 0 ? () => _select(options[index - 1]) : null,
        ),
        Expanded(
          child: Slider.adaptive(
            value: index.toDouble(),
            min: 0,
            max: (options.length - 1).toDouble(),
            divisions: options.length - 1,
            label: CanvasScale.format(_selected),
            semanticFormatterCallback: (value) =>
                CanvasScale.format(options[value.round()]),
            onChanged: (value) => _select(options[value.round()]),
          ),
        ),
        IconButton(
          tooltip: 'スケールを大きくする',
          icon: const Icon(Icons.add_rounded),
          onPressed: index < options.length - 1
              ? () => _select(options[index + 1])
              : null,
        ),
      ],
    );
  }

  /// 推奨スケールの目印
  Widget _buildRecommendedChip() {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
      decoration: BoxDecoration(
        color: colorScheme.primary,
        borderRadius: BorderRadius.circular(AppRadius.small),
      ),
      child: Text(
        'おすすめ',
        style: Theme.of(context)
            .textTheme
            .labelSmall
            ?.copyWith(color: colorScheme.onPrimary),
      ),
    );
  }

  // ─── 下書き ─────────────────────────────

  Widget _buildDraftsHeader(List<Map<String, dynamic>>? drafts) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          _sidePadding, AppSpacing.lg, _sidePadding, AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text('下書きから続ける', style: textTheme.titleLarge),
          const SizedBox(width: AppSpacing.sm),
          if (drafts != null && drafts.isNotEmpty)
            Text(
              '${drafts.length} 件',
              style: textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }

  String _formatSavedAt(Map<String, dynamic> draft) {
    final savedAt = DraftStore.savedAtOf(draft);
    if (savedAt == null) return '日時不明';
    return DateFormat('yyyy/MM/dd HH:mm').format(savedAt);
  }

  Widget _buildDraftCard(Map<String, dynamic> draft) {
    final strokes = Stroke.listFrom(draft['strokes']);
    // スケールを持たない古い下書きは、当時の初期値で開かれる
    final scale = (draft['scaleBarDistance'] as num?)?.toDouble() ??
        CanvasScale.defaultDistance;
    final savedAt = _formatSavedAt(draft);
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      label: '下書き $savedAt',
      child: Card.outlined(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => widget.onOpenDraft(draft),
          child: Stack(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                          AppSpacing.sm, AppSpacing.sm, AppSpacing.sm, 0),
                      child: Center(
                        child: _buildDraftThumbnail(draft, strokes),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(AppSpacing.lg,
                        AppSpacing.sm, AppSpacing.lg, AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          savedAt,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleSmall,
                        ),
                        // 幅が狭くても読めるよう、2 行まで折り返す
                        Text(
                          'スケール ${CanvasScale.format(scale)}・'
                          '軌跡 ${strokes.length} 本',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              // 縮小図の上に置くため、ボタンは自分の面（surface）を持つ。
              // 見た目は 40、指で触れる範囲は 48
              if (widget.onDeleteDraft != null)
                Positioned(
                  top: 0,
                  right: 0,
                  child: IconButton(
                    tooltip: '下書きを削除',
                    style: IconButton.styleFrom(
                      backgroundColor: colorScheme.surface,
                      foregroundColor: colorScheme.onSurfaceVariant,
                    ),
                    icon: const Icon(Icons.delete_outline_rounded),
                    onPressed: () => _confirmDeleteDraft(draft),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// 下書きのキャンバスを縮小して描く
  Widget _buildDraftThumbnail(
    Map<String, dynamic> draft,
    List<Stroke> strokes,
  ) {
    // 保存時のキャンバスの大きさ（なければ現在のキャンバスで代用）
    final savedWidth = (draft['canvasWidth'] as num?)?.toDouble() ?? 0.0;
    final savedHeight = (draft['canvasHeight'] as num?)?.toDouble() ?? 0.0;
    final width = savedWidth > 0 ? savedWidth : widget.canvasSize.width;
    final height = savedHeight > 0 ? savedHeight : _canvasHeight;

    // ストロークが参照する軌跡の座標を引き、キャンバス上の位置を割合にして描く
    final trajectories = <Map<String, dynamic>>[
      for (final stroke in strokes)
        if (widget.pointsOf?.call(stroke.trajectoryId) case final points?)
          {
            'positions': [
              for (final p in points)
                {'latitude': p.latitude, 'longitude': p.longitude},
            ],
            'position': {'dx': stroke.x / width, 'dy': stroke.y / height},
            'scale': stroke.scale,
            'rotation': stroke.rotation,
          },
    ];

    return LayoutBuilder(builder: (context, constraints) {
      final k = math.min(
          constraints.maxWidth / width, constraints.maxHeight / height);
      return Container(
        width: width * k,
        height: height * k,
        decoration: BoxDecoration(
          color: context.appColors.canvasBackground,
          border:
              Border.all(color: Theme.of(context).colorScheme.outlineVariant),
        ),
        child: ClipRect(
          child: FittedBox(
            fit: BoxFit.fill,
            child: SizedBox(
              width: width,
              height: height,
              child: CustomPaint(
                painter: DraftCanvasOverlayPainter(
                  trajectories: trajectories,
                  color: context.appColors.strokeNormal,
                  // 縮小後も線が見えるよう、縮小率の分だけ太く描く
                  strokeWidth: 1.6 / k,
                ),
              ),
            ),
          ),
        ),
      );
    });
  }

  Future<void> _confirmDeleteDraft(Map<String, dynamic> draft) async {
    final confirmed = await showAdaptiveDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog.adaptive(
        title: const Text('下書きを削除しますか？'),
        content: const Text('削除した下書きは元に戻せません。'),
        actions: [
          adaptiveDialogAction(
            context: dialogContext,
            label: 'キャンセル',
            onPressed: () => Navigator.pop(dialogContext, false),
          ),
          adaptiveDialogAction(
            context: dialogContext,
            label: '削除',
            isDestructive: true,
            onPressed: () => Navigator.pop(dialogContext, true),
          ),
        ],
      ),
    );
    if (confirmed == true) widget.onDeleteDraft?.call(draft);
  }
}
