import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:walk_tracker_app/home_shell.dart';

/// 記録のタブの代わり（作られた回数と、受け取ったルートを出す）
class _FakeRecordTab extends StatefulWidget {
  const _FakeRecordTab({
    required this.isActive,
    required this.suggestedRoute,
    required this.actions,
  });

  final bool isActive;
  final ValueNotifier<Map<String, dynamic>?> suggestedRoute;
  final HomeShellActions actions;

  static int created = 0;

  @override
  State<_FakeRecordTab> createState() => _FakeRecordTabState();
}

class _FakeRecordTabState extends State<_FakeRecordTab> {
  String? _routeName;

  @override
  void initState() {
    super.initState();
    _FakeRecordTab.created++;
    widget.suggestedRoute.addListener(_onRoute);
  }

  void _onRoute() {
    final route = widget.suggestedRoute.value;
    if (route == null) return;
    widget.suggestedRoute.value = null;
    setState(() => _routeName = route['name'] as String?);
  }

  @override
  void dispose() {
    widget.suggestedRoute.removeListener(_onRoute);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Text('記録 active=${widget.isActive} route=$_routeName'),
          TextButton(
            onPressed: () => widget.actions.openTab(HomeTab.create),
            child: const Text('作品の制作へ'),
          ),
        ],
      );
}

/// 記録以外のタブの代わり（作られた回数を数え、キャンバスと「このルートで歩く」を試せる）
class _FakeTab extends StatefulWidget {
  const _FakeTab(this.tab, this.actions);

  final HomeTab tab;
  final HomeShellActions actions;

  static final created = <HomeTab, int>{};

  @override
  State<_FakeTab> createState() => _FakeTabState();
}

class _FakeTabState extends State<_FakeTab> {
  @override
  void initState() {
    super.initState();
    _FakeTab.created.update(widget.tab, (n) => n + 1, ifAbsent: () => 1);
  }

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Text('タブ ${widget.tab.name}'),
          TextButton(
            onPressed: () => widget.actions.setCanvasOpen(true),
            child: const Text('キャンバスを開く'),
          ),
          TextButton(
            onPressed: () => widget.actions.walkRoute({'name': 'r1'}),
            child: const Text('このルートで歩く'),
          ),
        ],
      );
}

Future<void> _pumpShell(WidgetTester tester) async {
  _FakeRecordTab.created = 0;
  _FakeTab.created.clear();
  await tester.pumpWidget(MaterialApp(
    home: HomeShell(
      recordTabBuilder: (isActive, suggestedRoute, actions) => _FakeRecordTab(
          isActive: isActive, suggestedRoute: suggestedRoute, actions: actions),
      tabBuilder: (tab, actions) => _FakeTab(tab, actions),
    ),
  ));
}

Future<void> _selectTab(WidgetTester tester, String label) async {
  await tester.tap(find.descendant(
    of: find.byType(NavigationBar),
    matching: find.text(label),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('記録のタブから始まり、下のバーに 4 つのタブを出す', (tester) async {
    await _pumpShell(tester);

    expect(find.byType(NavigationBar), findsOneWidget);
    for (final label in ['軌跡の記録', '作品の制作', 'インポート', 'ギャラリー']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('記録 active=true route=null'), findsOneWidget);
  });

  testWidgets('記録のタブは残し、ほかのタブは選ぶたびに作り直す', (tester) async {
    await _pumpShell(tester);

    await _selectTab(tester, '作品の制作');
    expect(find.text('タブ create'), findsOneWidget);
    // 記録のタブは見えていないが残っていて、見えていないことを知っている
    expect(find.text('記録 active=false route=null', skipOffstage: false),
        findsOneWidget);

    await _selectTab(tester, 'ギャラリー');
    await _selectTab(tester, '作品の制作');
    expect(_FakeTab.created[HomeTab.create], 2);
    expect(_FakeTab.created[HomeTab.gallery], 1);

    await _selectTab(tester, '軌跡の記録');
    expect(find.text('記録 active=true route=null'), findsOneWidget);
    expect(_FakeRecordTab.created, 1);
  });

  testWidgets('作品の制作でキャンバスを開いている間は、下のバーを隠す', (tester) async {
    await _pumpShell(tester);
    await _selectTab(tester, '作品の制作');

    await tester.tap(find.text('キャンバスを開く'));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('「このルートで歩く」で記録のタブに移り、ルートを渡す', (tester) async {
    await _pumpShell(tester);
    await _selectTab(tester, '作品の制作');
    await tester.tap(find.text('キャンバスを開く'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('このルートで歩く'));
    await tester.pumpAndSettle();
    expect(find.text('記録 active=true route=r1'), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(_FakeRecordTab.created, 1);
  });

  testWidgets('戻るボタンは、記録以外のタブでは記録のタブに戻す', (tester) async {
    await _pumpShell(tester);
    await _selectTab(tester, 'ギャラリー');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('記録 active=true route=null'), findsOneWidget);
  });

  testWidgets('キャンバスを開いているときの戻るボタンは、シェルでは扱わない', (tester) async {
    await _pumpShell(tester);
    await _selectTab(tester, '作品の制作');
    await tester.tap(find.text('キャンバスを開く'));
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    // キャンバスの「戻る」はキャンバスの側で扱うため、タブは変わらない
    expect(find.text('タブ create'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('記録のタブから、作品の制作のタブに移れる（ルートを作りに行くとき）',
      (tester) async {
    await _pumpShell(tester);

    await tester.tap(find.text('作品の制作へ'));
    await tester.pumpAndSettle();
    expect(find.text('タブ create'), findsOneWidget);
    expect(find.text('記録 active=false route=null', skipOffstage: false),
        findsOneWidget);
  });
}
