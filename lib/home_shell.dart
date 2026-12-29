import 'package:flutter/material.dart';

import 'artwork_creation_screen.dart';
import 'artwork_list_screen.dart';
import 'garmin_import_screen.dart';
import 'walking_tracker_screen.dart';

/// 下のナビゲーションバーで切り替える主要な画面（タブ）
enum HomeTab {
  record('軌跡の記録', Icons.location_on_rounded),
  create('作品の制作', Icons.brush_rounded),
  importTrajectories('インポート', Icons.download_rounded),
  gallery('ギャラリー', Icons.collections_rounded);

  const HomeTab(this.label, this.icon);

  /// タブの名前（狭い画面でも 4 つ並ぶよう、どれも 5 文字にそろえる）
  final String label;
  final IconData icon;
}

/// タブの画面から、タブの外の動きを頼む窓口
class HomeShellActions {
  const HomeShellActions({
    required this.setCanvasOpen,
    required this.walkRoute,
    required this.openTab,
  });

  /// 作品の制作でキャンバスを開いているか（開いている間は下のバーを隠す）
  final ValueChanged<bool> setCanvasOpen;

  /// ルート提案で「このルートで歩く」が選ばれたとき、記録のタブに移ってルート追従にする
  /// （{'routePath': List<LatLng>, 'metadata': Map}）
  final ValueChanged<Map<String, dynamic>> walkRoute;

  /// ほかのタブに移る（保存したルートが無いときに、作品の制作でルートを作る など）
  final ValueChanged<HomeTab> openTab;
}

/// 主要な画面を、下のナビゲーションバー（Material 3 の NavigationBar）で切り替える（#128）
///
/// - 記録のタブは、記録と地図の状態を保つため、ほかのタブを見ている間も残しておく。
///   記録中は、ほかのタブを見ていても記録を続ける。見えていない間は、地図に現在地を出さない
/// - ほかのタブは、選ぶたびに作り直し、いつも最新の内容を出す
/// - 作品の制作のキャンバスと、一覧などから開いた画面ではバーを出さない
///   （開いた画面は、この画面の上に重ねて表示する）
/// - Android の戻るボタンは、記録以外のタブでは記録のタブに戻す
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, this.recordTabBuilder, this.tabBuilder});

  /// 記録のタブを作る（テストで差し替える。既定は WalkingTrackerScreen）
  final Widget Function(
      bool isActive,
      ValueNotifier<Map<String, dynamic>?> suggestedRoute,
      HomeShellActions actions)? recordTabBuilder;

  /// 記録以外のタブを作る（テストで差し替える）
  final Widget Function(HomeTab tab, HomeShellActions actions)? tabBuilder;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  HomeTab _tab = HomeTab.record;

  // 作品の制作でキャンバスを開いているか
  bool _canvasOpen = false;

  // 「このルートで歩く」で選ばれたルート（記録のタブが受け取ったら null に戻す）
  final _suggestedRoute = ValueNotifier<Map<String, dynamic>?>(null);

  late final _actions = HomeShellActions(
    setCanvasOpen: (open) {
      if (!mounted || open == _canvasOpen) return;
      setState(() => _canvasOpen = open);
    },
    walkRoute: (route) {
      if (!mounted) return;
      setState(() {
        _tab = HomeTab.record;
        _canvasOpen = false;
      });
      _suggestedRoute.value = route;
    },
    openTab: (tab) {
      if (mounted) _select(tab);
    },
  );

  @override
  void dispose() {
    _suggestedRoute.dispose();
    super.dispose();
  }

  void _select(HomeTab tab) {
    if (tab == _tab) return;
    setState(() {
      _tab = tab;
      _canvasOpen = false;
    });
  }

  Widget _buildRecordTab(bool isActive) =>
      widget.recordTabBuilder?.call(isActive, _suggestedRoute, _actions) ??
      WalkingTrackerScreen(
        isActive: isActive,
        suggestedRoute: _suggestedRoute,
        onOpenCreation: () => _actions.openTab(HomeTab.create),
      );

  Widget _buildTab(HomeTab tab) {
    final builder = widget.tabBuilder;
    if (builder != null) return builder(tab, _actions);
    return switch (tab) {
      HomeTab.create => ArtworkCreationScreen(
          onCanvasOpenChanged: _actions.setCanvasOpen,
          onWalkRoute: _actions.walkRoute,
        ),
      HomeTab.importTrajectories => const GarminImportScreen(),
      HomeTab.gallery => ArtworkListScreen(
          onOpenCreation: () => _actions.openTab(HomeTab.create),
        ),
      // 記録のタブは _buildRecordTab で作り、常に残しておく
      HomeTab.record => const SizedBox.shrink(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final isRecord = _tab == HomeTab.record;
    final showBar = !(_tab == HomeTab.create && _canvasOpen);
    return PopScope(
      canPop: isRecord,
      onPopInvokedWithResult: (didPop, _) {
        // キャンバスの「戻る」は、キャンバスの側で扱う（制作のホームに戻る）
        if (didPop || _canvasOpen) return;
        _select(HomeTab.record);
      },
      child: Scaffold(
        body: IndexedStack(
          index: isRecord ? 0 : 1,
          children: [
            _buildRecordTab(isRecord),
            if (isRecord)
              const SizedBox.shrink()
            else
              KeyedSubtree(key: ValueKey(_tab), child: _buildTab(_tab)),
          ],
        ),
        bottomNavigationBar: showBar
            ? NavigationBar(
                selectedIndex: _tab.index,
                onDestinationSelected: (index) =>
                    _select(HomeTab.values[index]),
                destinations: [
                  for (final tab in HomeTab.values)
                    NavigationDestination(icon: Icon(tab.icon), label: tab.label),
                ],
              )
            : null,
      ),
    );
  }
}
