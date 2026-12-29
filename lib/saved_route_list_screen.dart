import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:intl/intl.dart';
import 'database_helper.dart';
import 'route_generation_screen.dart';
import 'theme/app_colors.dart';
import 'theme/app_spacing.dart';
import 'widgets/adaptive_dialog_action.dart';

/// ルート提案で保存したルートの一覧
///
/// 選択すると {'routePath': List<LatLng>, 'metadata': Map} を返して閉じる。
/// ルートが無いときに「作品の制作でルートを作る」を押すと、[openCreationResult] を返して閉じる
class SavedRouteListScreen extends StatefulWidget {
  const SavedRouteListScreen({super.key});

  /// 作品の制作でルートを作るために閉じたときの結果
  static const String openCreationResult = 'openCreation';

  @override
  State<SavedRouteListScreen> createState() => _SavedRouteListScreenState();
}

class _SavedRouteListScreenState extends State<SavedRouteListScreen> {
  final DatabaseHelper _dbHelper = DatabaseHelper();
  List<Map<String, dynamic>>? _routes;

  @override
  void initState() {
    super.initState();
    _loadRoutes();
  }

  Future<void> _loadRoutes() async {
    try {
      final routes = await _dbHelper.getSavedRoutes();
      if (!mounted) return;
      setState(() => _routes = routes);
    } catch (e) {
      debugPrint('ルートの読み込みエラー: $e');
      if (!mounted) return;
      setState(() => _routes = []);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ルートを読み込めませんでした。もう一度お試しください。')),
      );
    }
  }

  List<LatLng> _toLatLngs(Map<String, dynamic> route) {
    final points =
        route[DatabaseHelper.columnRoutePoints] as List<Map<String, dynamic>>;
    return points
        .map((p) => LatLng(
              (p['latitude'] as num).toDouble(),
              (p['longitude'] as num).toDouble(),
            ))
        .toList();
  }

  void _selectRoute(Map<String, dynamic> route) {
    Navigator.pop(context, {
      'routePath': _toLatLngs(route),
      'metadata': {
        'distance': route[DatabaseHelper.columnRouteDistance],
        'name': route[DatabaseHelper.columnRouteName],
        'savedRouteId': route[DatabaseHelper.columnRouteId],
      },
    });
  }

  /// 削除する前に確かめる（削除したルートは元に戻せないため）
  Future<bool> _confirmDelete(Map<String, dynamic> route) async {
    final confirmed = await showAdaptiveDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog.adaptive(
        title: Text('「${route[DatabaseHelper.columnRouteName]}」を削除しますか？'),
        content: const Text('削除したルートは元に戻せません。'),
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
    return confirmed == true;
  }

  Future<void> _deleteRoute(Map<String, dynamic> route) async {
    final id = route[DatabaseHelper.columnRouteId] as int;
    setState(() => _routes!.remove(route));
    await _dbHelper.deleteSavedRoute(id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text('「${route[DatabaseHelper.columnRouteName]}」を削除しました')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('保存したルート')),
      body: _routes == null
          ? const Center(child: CircularProgressIndicator.adaptive())
          : _routes!.isEmpty
              ? _buildEmptyState()
              : ListView.separated(
                  itemCount: _routes!.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, index) =>
                      _buildRouteTile(_routes![index]),
                ),
    );
  }

  Widget _buildEmptyState() {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.route_rounded,
                size: 64, color: colorScheme.onSurfaceVariant),
            const SizedBox(height: AppSpacing.lg),
            Text('保存したルートはまだありません', style: textTheme.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            Text(
              '作品の制作画面のルート提案ボタンから\nキャンバスに形を描くとルートを作成・保存できます',
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium
                  ?.copyWith(color: colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: AppSpacing.xl),
            // 次の操作（定義書の「空の状態」）
            FilledButton.icon(
              onPressed: () => Navigator.pop(
                  context, SavedRouteListScreen.openCreationResult),
              icon: const Icon(Icons.brush_rounded),
              label: const Text('作品の制作でルートを作る'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRouteTile(Map<String, dynamic> route) {
    final distanceKm =
        (route[DatabaseHelper.columnRouteDistance] as num).toDouble() / 1000;
    final createdAt =
        DateTime.tryParse(route[DatabaseHelper.columnRouteCreatedAt] as String);

    final colorScheme = Theme.of(context).colorScheme;
    final appColors = context.appColors;
    return Dismissible(
      key: ValueKey(route[DatabaseHelper.columnRouteId]),
      direction: DismissDirection.endToStart,
      background: Container(
        color: colorScheme.error,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
        child: Icon(Icons.delete_rounded, color: colorScheme.onError),
      ),
      confirmDismiss: (_) => _confirmDelete(route),
      onDismissed: (_) => _deleteRoute(route),
      child: ListTile(
        leading: Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(AppRadius.small),
          ),
          child: CustomPaint(
            // これから歩くルートは緑（歩いた軌跡の青と分ける）
            painter: RoutePreviewPainter(
              route: _toLatLngs(route),
              color: appColors.suggestedRoute,
              startColor: appColors.routeSketchStart,
              endColor: appColors.routeSketchEnd,
            ),
          ),
        ),
        title: Text(route[DatabaseHelper.columnRouteName] as String),
        subtitle: Text(
          '${distanceKm.toStringAsFixed(2)} km'
          '${createdAt != null ? '  ・  ${DateFormat('yyyy/MM/dd HH:mm').format(createdAt)}' : ''}',
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => _selectRoute(route),
      ),
    );
  }
}
