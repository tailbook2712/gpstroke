import 'dart:async';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path/path.dart' as p;
import 'package:tutorial_coach_mark/tutorial_coach_mark.dart';
import 'activity_file_loader.dart';
import 'garmin_personal_service.dart';
import 'tcx_parser.dart';
import 'healthkit_service.dart';
import 'theme/app_colors.dart';
import 'theme/app_spacing.dart';
import 'trajectory.dart';
import 'trajectory_record_info.dart';
import 'trajectory_store.dart';
import 'utils/display_format.dart';
import 'utils/step_estimation.dart';
import 'widgets/adaptive_dialog_action.dart';

/// 軌跡のインポート：Apple Watch（ヘルスケア）のワークアウトや、
/// ファイル（.tcx / .fit / .zip）のアクティビティを軌跡として保存する。
/// Garmin のキーを渡してビルドしたときだけ、Garmin から同期するタブも出す（開発者の端末用。#184）
class GarminImportScreen extends StatefulWidget {
  const GarminImportScreen(
      {super.key,
      this.healthKitService,
      this.garminPersonalService,
      this.isTrajectorySaved});

  /// ヘルスケアとのやり取り（テストで差し替える。省略すると実際のヘルスケアを使う）
  final HealthKitService? healthKitService;

  /// Garmin の Personal API とのやり取り（テストで差し替える。
  /// 省略すると、キーを渡してビルドしたときだけ実際の API を使う）
  final GarminPersonalService? garminPersonalService;

  /// その軌跡（グループ ID）をもう保存しているか（テストで差し替える。
  /// 省略すると、保存した軌跡（TrajectoryStore）から調べる）
  final Future<bool> Function(String groupId)? isTrajectorySaved;

  @override
  State<GarminImportScreen> createState() => _GarminImportScreenState();
}

class _GarminImportScreenState extends State<GarminImportScreen>
    with SingleTickerProviderStateMixin {
  late final HealthKitService _healthKitService =
      widget.healthKitService ?? HealthKitService();
  late final Future<bool> Function(String groupId) _isTrajectorySaved =
      widget.isTrajectorySaved ?? TrajectoryStore.contains;
  final List<GarminActivityData> _importedActivities = []; // ファイルから読み込んだもの
  bool _isLoading = false;
  double _userHeightCm = defaultUserHeightCm;

  /// インポートの方法のタブ（2 つ以上あるときだけ。ヘルスケアが使えるかを確かめてから作る）
  TabController? _tabController;

  // Garmin の Personal API（キーを渡してビルドしたときだけ。#184）
  late final GarminPersonalService? _garminService =
      widget.garminPersonalService ??
          (GarminPersonalService.isEnabled ? GarminPersonalService() : null);
  bool _isGarminSyncing = false; // 同期か「さらに前」を読み込んでいる間
  bool _isGarminAppending = false; // 読み込んでいるのが「さらに前」か
  bool _hasGarminSynced = false;
  List<GarminActivityData> _garminActivities = [];
  final Set<String> _selectedGarminGroupIds = {}; // 保存対象として選んだもの
  DateTime? _garminLoadedFrom; // 読み込んだ期間の始まりの日付（ここより前は「さらに前」で足す）

  /// 同期した一覧を 1 回に読む日数（Apple Watch・Garmin の、同期と「さらに前」のどちらも）
  static const int _syncWindowDays = 30;

  // スマートウォッチ（HealthKit）連携
  bool _isHealthKitChecked = false; // ヘルスケアが使えるかを確かめ終えたか
  bool _isHealthKitAvailable = false;
  bool _isHealthKitConnected = false;
  bool _isSyncing = false; // 同期か「さらに前」を読み込んでいる間
  bool _isAppending = false; // 読み込んでいるのが「さらに前」か
  bool _hasSynced = false;
  List<SmartwatchWorkout> _syncedWorkouts = [];
  DateTime? _workoutsLoadedFrom; // 読み込んだ期間の始まりの日付（ここより前は「さらに前」で足す）
  Set<String> _savedGroupIds = {};
  final Set<String> _selectedWorkoutGroupIds = {}; // 保存対象として選んだワークアウト

  // 同期した一覧（Apple Watch・Garmin）で、インポート済みを隠すか。
  // 初めは出し、煩わしければチップで隠す。選んだ状態は覚えておき、2 つのタブで同じにする
  static const String _hideImportedKey = 'import_hide_imported';
  bool _hideImported = false;

  // コーチマークで照らすもの（#180）
  static const String _coachMarkShownKey = 'coach_mark_import_shown';
  final GlobalKey _tabBarKey = GlobalKey();
  final GlobalKey _healthKitButtonKey = GlobalKey(); // 「ヘルスケアと接続」か「データを同期」
  final GlobalKey _fileButtonKey = GlobalKey();

  /// 幅いっぱいのボタン（高さは記録の画面・制作のホームと同じ 48）
  static final ButtonStyle _wideButtonStyle =
      FilledButton.styleFrom(minimumSize: const Size.fromHeight(48));

  /// 保存対象（選択した Apple Watch のワークアウト + 選択した Garmin のアクティビティ + 読み込んだファイル）
  List<GarminActivityData> get _activitiesToSave => [
        ..._syncedWorkouts.map((w) => w.activity).where(
            (a) => _selectedWorkoutGroupIds.contains(a.generateGroupId())),
        ..._garminActivities.where(
            (a) => _selectedGarminGroupIds.contains(a.generateGroupId())),
        ..._importedActivities,
      ];

  /// 出すタブ。ヘルスケアが使える端末は Apple Watch、キーを渡したビルドは Garmin を足す。
  /// 3 つ並ぶと長い名前は入らないため、Garmin があるときは短い名前にする
  List<({String label, List<Widget> Function() build})> get _tabs {
    final short = _garminService != null;
    return [
      if (_isHealthKitAvailable)
        (
          label: short ? 'Apple Watch' : 'Apple Watch と同期',
          build: _buildAppleWatchTab
        ),
      (label: short ? 'ファイル' : 'ファイルをインポート', build: _buildFileTab),
      if (_garminService != null) (label: 'Garmin', build: _buildGarminTab),
    ];
  }

  @override
  void initState() {
    super.initState();
    _loadUserHeight();
    _loadHideImported();
    _initHealthKit();
  }

  @override
  void dispose() {
    _tabController?.dispose();
    super.dispose();
  }

  /// ヘルスケア連携の状態を確認し、初回は接続するか尋ねる
  Future<void> _initHealthKit() async {
    var available = false;
    var connected = false;
    try {
      available = await _healthKitService.isAvailable();
      connected = available && await _healthKitService.isConnected();
    } catch (e) {
      // 確かめられなかったときは、ファイルのインポートだけを出す
      debugPrint('❌ ヘルスケアの状態の確認エラー: $e');
    }
    if (!mounted) return;
    setState(() {
      _isHealthKitChecked = true;
      _isHealthKitAvailable = available;
      _isHealthKitConnected = connected;
      final tabCount = _tabs.length;
      if (tabCount > 1) {
        _tabController = TabController(length: tabCount, vsync: this);
      }
    });

    // 初めてなら、画面の説明を先に見せてから、接続するかを尋ねる
    await _showCoachMarkIfNeeded();
    if (!mounted) return;

    if (available &&
        !connected &&
        !await _healthKitService.hasShownConnectPrompt()) {
      await _healthKitService.markConnectPromptShown();
      if (!mounted) return;
      _showConnectPromptDialog();
    }
  }

  // 初めて開いたときに、インポートの方法をコーチマークで案内する（1 回だけ。#180）
  //
  // ヘルスケアが使えるかを確かめてから出す（タブを出すかがそこで決まるため）。
  // ヘルスケアが使える端末は、上のタブと「ヘルスケアと接続」（接続済みなら「データを同期」）、
  // 使えない端末（Android など）は「ファイルを選択」を照らす。
  // 閉じるまで待つので、そのあとに出す「ヘルスケアと接続しますか？」とは重ならない。
  // 見た目は記録の画面・作品の制作・作品詳細と同じ
  Future<void> _showCoachMarkIfNeeded() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_coachMarkShownKey) ?? false) return;
    // タブとボタンが描かれるのを待つ
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final keys = _isHealthKitAvailable
        ? [_tabBarKey, _healthKitButtonKey]
        : [_fileButtonKey];
    // 案内するものがまだ描かれていないときは出さない（次に開いたときに出す）
    if (keys.any((key) => key.currentContext == null)) return;

    // コーチマークは画面を覆い、その上に文字を出す（テーマの inverse の色の組）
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
    TargetFocus target(String id, GlobalKey key, String title, String body) =>
        TargetFocus(
          identify: id,
          keyTarget: key,
          shape: ShapeLightFocus.RRect,
          radius: 12,
          paddingFocus: 8,
          enableOverlayTab: true,
          contents: [
            TargetContent(
              align: ContentAlign.bottom,
              child: coachMarkText(title, body),
            ),
          ],
        );

    final targets = _isHealthKitAvailable
        ? [
            target('import_tabs', _tabBarKey, 'インポートの方法',
                'Apple Watch で記録したワークアウトは左のタブ、Garmin などのファイルは右のタブから、軌跡として保存できます'),
            target('healthkit_button', _healthKitButtonKey, 'ヘルスケアと同期',
                '直近 30 日のルート付きのワークアウトから、保存するものを選べます'),
          ]
        : [
            target('file_button', _fileButtonKey, 'ファイルから軌跡を作る',
                'Garmin Connect などから書き出した .tcx / .fit / .zip を選ぶと、軌跡として保存できます'),
          ];

    final closed = Completer<void>();
    void markShown() {
      prefs.setBool(_coachMarkShownKey, true);
      if (!closed.isCompleted) closed.complete();
    }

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
    return closed.future;
  }

  /// 初めて開いたときに、ヘルスケアと接続するかを尋ねる
  void _showConnectPromptDialog() {
    showAdaptiveDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog.adaptive(
        title: const Text('ヘルスケアと接続しますか？'),
        content: const Text(
          'Apple Watch で記録したワークアウトを、ヘルスケアを通して軌跡としてインポートできます。',
        ),
        actions: [
          adaptiveDialogAction(
            context: dialogContext,
            label: 'あとで',
            onPressed: () => Navigator.pop(dialogContext),
          ),
          // いちばん選ばれそうで安全な操作なので、iOS では太字にする
          adaptiveDialogAction(
            context: dialogContext,
            label: '接続する',
            isDefault: true,
            onPressed: () {
              Navigator.pop(dialogContext);
              _connectHealthKit();
            },
          ),
        ],
      ),
    );
  }

  Future<void> _connectHealthKit() async {
    try {
      final success = await _healthKitService.connect();
      if (!mounted) return;
      setState(() {
        _isHealthKitConnected = success;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content:
              Text(success ? 'ヘルスケアと接続しました' : 'ヘルスケアと接続できませんでした。もう一度お試しください。'),
        ),
      );
    } catch (e) {
      print('❌ ヘルスケア接続エラー: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ヘルスケアと接続できませんでした。もう一度お試しください。')),
      );
    }
  }

  /// 同期で読む期間：今日までの 30 日（日付。両端を含む）
  static ({DateTime from, DateTime to}) _latestWindow() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return (
      from: today.subtract(const Duration(days: _syncWindowDays)),
      to: today
    );
  }

  /// 「さらに前」で読む期間：[loadedFrom] の前日までの 30 日（日付。両端を含む）
  static ({DateTime from, DateTime to}) _windowBefore(DateTime loadedFrom) {
    final to = loadedFrom.subtract(const Duration(days: 1));
    return (from: to.subtract(const Duration(days: _syncWindowDays)), to: to);
  }

  /// ヘルスケアの、直近 30 日のルート付きワークアウトを取る。
  /// 一覧は読み直し、さかのぼった分は捨てる
  Future<void> _syncWorkouts() async {
    final window = _latestWindow();
    await _loadWorkouts(from: window.from, to: window.to, append: false);
  }

  /// 読み込んだ期間の、さらに前の 30 日を足す
  Future<void> _loadEarlierWorkouts() async {
    final loadedFrom = _workoutsLoadedFrom;
    if (loadedFrom == null) return;
    final window = _windowBefore(loadedFrom);
    await _loadWorkouts(from: window.from, to: window.to, append: true);
  }

  /// [from]〜[to]（日付。両端を含む）のワークアウトを取り、一覧を入れ替えるか（[append] が false）、
  /// 後ろに足す（true）
  Future<void> _loadWorkouts({
    required DateTime from,
    required DateTime to,
    required bool append,
  }) async {
    setState(() {
      _isSyncing = true;
      _isAppending = append;
    });
    try {
      final workouts = await _healthKitService.fetchWorkouts(
          userHeightCm: _userHeightCm, from: from, to: to);
      final savedGroupIds = <String>{};
      for (final workout in workouts) {
        final groupId = workout.activity.generateGroupId();
        if (await _isTrajectorySaved(groupId)) {
          savedGroupIds.add(groupId);
        }
      }
      if (!mounted) return;
      setState(() {
        // 期間の境目で重なったものは 1 つにまとめ、新しい順に並べる
        final byId = {
          if (append)
            for (final w in _syncedWorkouts) w.activity.generateGroupId(): w,
          for (final w in workouts) w.activity.generateGroupId(): w,
        };
        _syncedWorkouts = byId.values.toList()
          ..sort(
              (a, b) => b.activity.recordDate.compareTo(a.activity.recordDate));
        _workoutsLoadedFrom = from;
        // Garmin のタブで分かったインポート済みも残す
        _savedGroupIds = {..._savedGroupIds, ...savedGroupIds};
        _hasSynced = true;
        _isSyncing = false;
      });
    } catch (e) {
      print('❌ ワークアウト同期エラー: $e');
      if (!mounted) return;
      setState(() {
        _isSyncing = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ワークアウトを読み込めませんでした。もう一度お試しください。')),
      );
    }
  }

  /// Garmin Connect に同期された、直近 30 日のルートのあるアクティビティを取る（#184）。
  /// 一覧は読み直し、さかのぼった分は捨てる
  Future<void> _syncGarmin() async {
    final window = _latestWindow();
    await _loadGarmin(from: window.from, to: window.to, append: false);
  }

  /// 読み込んだ期間の、さらに前の 30 日を足す
  Future<void> _loadEarlierGarmin() async {
    final loadedFrom = _garminLoadedFrom;
    if (loadedFrom == null) return;
    final window = _windowBefore(loadedFrom);
    await _loadGarmin(from: window.from, to: window.to, append: true);
  }

  /// [from]〜[to]（日付。両端を含む）のアクティビティを取り、一覧を入れ替えるか（[append] が false）、
  /// 後ろに足す（true）
  Future<void> _loadGarmin({
    required DateTime from,
    required DateTime to,
    required bool append,
  }) async {
    final service = _garminService;
    if (service == null) return;
    setState(() {
      _isGarminSyncing = true;
      _isGarminAppending = append;
    });
    try {
      final activities = await service.fetchActivities(
          userHeightCm: _userHeightCm, from: from, to: to);
      final savedGroupIds = <String>{};
      for (final activity in activities) {
        final groupId = activity.generateGroupId();
        if (await _isTrajectorySaved(groupId)) {
          savedGroupIds.add(groupId);
        }
      }
      if (!mounted) return;
      setState(() {
        // 期間の境目で重なったものは 1 つにまとめ、新しい順に並べる
        final byId = {
          if (append)
            for (final a in _garminActivities) a.generateGroupId(): a,
          for (final a in activities) a.generateGroupId(): a,
        };
        _garminActivities = byId.values.toList()
          ..sort((a, b) => b.recordDate.compareTo(a.recordDate));
        _garminLoadedFrom = from;
        _savedGroupIds = {..._savedGroupIds, ...savedGroupIds};
        _hasGarminSynced = true;
        _isGarminSyncing = false;
      });
    } catch (e) {
      debugPrint('❌ Garmin の同期エラー: $e');
      if (!mounted) return;
      setState(() {
        _isGarminSyncing = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Garmin のアクティビティを読み込めませんでした。もう一度お試しください。')),
      );
    }
  }

  /// Garmin のアクティビティの保存対象の選択を切り替え
  void _toggleGarminActivity(GarminActivityData activity) {
    final groupId = activity.generateGroupId();
    setState(() {
      if (!_selectedGarminGroupIds.remove(groupId)) {
        _selectedGarminGroupIds.add(groupId);
      }
    });
  }

  /// 同期したワークアウトの保存対象の選択を切り替え
  void _toggleSyncedWorkout(SmartwatchWorkout workout) {
    final groupId = workout.activity.generateGroupId();
    setState(() {
      if (!_selectedWorkoutGroupIds.remove(groupId)) {
        _selectedWorkoutGroupIds.add(groupId);
      }
    });
  }

  /// 読み込んだファイルを保存待ちリストに追加する。インポート済み（同じ groupId の軌跡がある）ものと、
  /// すでに保存対象にあるものは除外し、除外した件数を返す
  Future<({int alreadySaved, int alreadyQueued})> _queueActivities(
      List<GarminActivityData> activities) async {
    final queuedGroupIds =
        _activitiesToSave.map((a) => a.generateGroupId()).toSet();
    final toAdd = <GarminActivityData>[];
    int alreadySaved = 0;
    int alreadyQueued = 0;

    for (final activity in activities) {
      final groupId = activity.generateGroupId();
      if (queuedGroupIds.contains(groupId)) {
        alreadyQueued++;
      } else if (await _isTrajectorySaved(groupId)) {
        alreadySaved++;
        _savedGroupIds.add(groupId);
      } else {
        queuedGroupIds.add(groupId);
        toAdd.add(activity);
      }
    }

    if (mounted) {
      setState(() {
        _importedActivities.addAll(toAdd);
      });
    }
    return (alreadySaved: alreadySaved, alreadyQueued: alreadyQueued);
  }

  bool _isSelected(SmartwatchWorkout workout) =>
      _selectedWorkoutGroupIds.contains(workout.activity.generateGroupId());

  /// 「インポート済みを隠す」の状態を読み込む（保存していなければ出す）
  Future<void> _loadHideImported() async {
    final prefs = await SharedPreferences.getInstance();
    final hide = prefs.getBool(_hideImportedKey) ?? false;
    if (!mounted) return;
    setState(() => _hideImported = hide);
  }

  Future<void> _setHideImported(bool hide) async {
    setState(() => _hideImported = hide);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_hideImportedKey, hide);
  }

  /// SharedPreferencesから身長を読み込み
  Future<void> _loadUserHeight() async {
    final height = await loadUserHeightCm();
    if (!mounted) return;
    setState(() {
      _userHeightCm = height;
    });
  }

  /// 身長を保存
  Future<void> _saveUserHeight(double height) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(userHeightPrefKey, height);
    if (!mounted) return;
    setState(() {
      _userHeightCm = height;
    });
  }

  /// 身長を入力してもらう（ファイルに歩数が無いとき、歩数を推定するのに使う）
  ///
  /// 入力欄があるため、iOS でも Material のダイアログにする（作品名の入力と同じ）
  Future<void> _showHeightInputDialog() async {
    final controller =
        TextEditingController(text: _userHeightCm.toStringAsFixed(1));
    String? errorText;

    final height = await showDialog<double>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('身長を入力'),
          content: TextField(
            controller: controller,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: '身長（cm）',
              hintText: '例：160',
              helperText: 'ファイルに歩数が記録されていないときは、身長から歩幅を出して、距離から歩数を推定します',
              helperMaxLines: 3,
              // 正しくない値は、入力欄の下に出す（定義書の「文字の入力」）
              errorText: errorText,
              errorMaxLines: 2,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('キャンセル'),
            ),
            TextButton(
              onPressed: () {
                final value = double.tryParse(controller.text);
                if (value == null || value <= 0) {
                  setDialogState(() => errorText = '身長を数字で入力してください');
                  return;
                }
                Navigator.pop(dialogContext, value);
              },
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );
    // ダイアログの閉じるアニメーション中も参照されるため controller は dispose しない
    if (height == null || !mounted) return;

    await _saveUserHeight(height);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('身長を ${height.toStringAsFixed(1)} cm にしました')),
    );
  }

  /// アクティビティファイルを選択してインポート
  Future<void> _pickAndImportFile() async {
    try {
      print('📂 ファイルピッカーを開く');
      // Android では拡張子 'tcx' を MIME タイプに解決できず
      // FileType.custom + allowedExtensions が
      // PlatformException(Unsupported filter) を投げる端末があるため、
      // FileType.any で選択させ、拡張子は選択後に検証する。
      final result = await FilePicker.platform.pickFiles(
        type: FileType.any,
        allowMultiple: true,
      );
      if (result == null || result.files.isEmpty) return;

      final paths = <String>[];
      for (final file in result.files) {
        if (file.path != null && ActivityFileLoader.isSupported(file.name)) {
          paths.add(file.path!);
        } else {
          print('⚠️ 対応していないファイルが選択されました: ${file.name}');
        }
      }
      if (paths.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('.tcx / .fit / .zip 形式のファイルを選択してください')),
        );
        return;
      }

      await _importFiles(paths);
    } catch (e) {
      print('❌ ファイルピッカーエラー: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ファイルを開けませんでした。もう一度お試しください。')),
      );
    }
  }

  /// ファイルを解析して保存待ちリストに追加
  Future<void> _importFiles(List<String> paths) async {
    setState(() {
      _isLoading = true;
    });

    final activities = <GarminActivityData>[];
    final failedFiles = <String>[];
    for (final path in paths) {
      print('📄 ファイルを読み込み: $path (身長: ${_userHeightCm.toStringAsFixed(1)}cm)');
      try {
        final parsed = await ActivityFileLoader.load(
          path,
          userHeightCm: _userHeightCm,
        );
        if (parsed.isEmpty) {
          failedFiles.add(p.basename(path));
        }
        activities.addAll(parsed);
      } catch (e) {
        print('❌ ファイル読み込みエラー: $e');
        failedFiles.add(p.basename(path));
      }
    }

    final skipped = await _queueActivities(activities);
    if (!mounted) return;
    setState(() {
      _isLoading = false;
    });

    final addedCount =
        activities.length - skipped.alreadySaved - skipped.alreadyQueued;
    final messages = [
      if (addedCount > 0) '$addedCount 件のアクティビティを読み込みました',
      if (skipped.alreadySaved > 0) 'インポート済みの ${skipped.alreadySaved} 件は除きました',
      if (skipped.alreadyQueued > 0) 'リストにある ${skipped.alreadyQueued} 件は除きました',
      if (failedFiles.isNotEmpty) '読み込めなかったファイル：${failedFiles.join('、')}',
    ];
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(messages.join('\n'))),
    );
  }

  /// 読み込んだアクティビティを、保存前のリストから外す
  void _removeActivity(int index) {
    setState(() {
      _importedActivities.removeAt(index);
    });
  }

  /// 保存の対象に選んだアクティビティを、すべて外す
  void _clearSelection() {
    setState(() {
      _importedActivities.clear();
      _selectedWorkoutGroupIds.clear();
      _selectedGarminGroupIds.clear();
    });
  }

  /// 保存対象のアクティビティを、すべて軌跡として保存
  Future<void> _saveAllActivities() async {
    final activitiesToSave = _activitiesToSave;
    if (activitiesToSave.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('保存するアクティビティがありません')),
      );
      return;
    }

    try {
      setState(() {
        _isLoading = true;
      });

      int savedCount = 0;

      // ヘルスケアから同期したワークアウト（それ以外はファイルから読み込んだもの）
      final healthKitGroupIds =
          _syncedWorkouts.map((w) => w.activity.generateGroupId()).toSet();
      // Garmin のサーバーから同期したアクティビティ（source は garmin のまま、
      // 取り込み方を別の項目で残す）
      final garminApiGroupIds =
          _garminActivities.map((a) => a.generateGroupId()).toSet();

      for (final activity in activitiesToSave) {
        // 2 点未満の記録は軌跡にならないため保存しない
        if (activity.positions.length < 2) continue;

        final groupId = activity.generateGroupId();
        // 同じ ID の軌跡が既にあれば保存しない（インポート済み）
        final saved = await TrajectoryStore.add(
          Trajectory(
            id: groupId,
            source: healthKitGroupIds.contains(groupId)
                ? TrajectorySource.healthkit
                : TrajectorySource.garmin,
            points: activity.positions,
            distanceKm: activity.distance,
            steps: activity.steps,
            stepsEstimated: activity.isStepsEstimated,
          ),
          recordInfo: TrajectoryRecordInfo.imported(
            groupId,
            healthKitIds: healthKitGroupIds,
            garminApiIds: garminApiGroupIds,
          ),
        );
        // この画面に残るため、保存した（または保存済みだった）ものは「インポート済み」と出す
        _savedGroupIds.add(groupId);
        if (!saved) continue;

        savedCount++;
      }

      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _importedActivities.clear();
        _selectedWorkoutGroupIds.clear();
        _selectedGarminGroupIds.clear();
      });

      // 下のナビゲーションバーのタブなので、保存した後もこの画面に残る
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$savedCount 件の軌跡を保存しました')),
      );
    } catch (e) {
      debugPrint('❌ 軌跡の保存エラー: $e');
      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('軌跡を保存できませんでした。もう一度お試しください。')),
      );
    }
  }

  /// タブの上の、説明とボタンのまとまり
  Widget _buildIntroCard({required List<Widget> children}) {
    return Card.outlined(
      margin: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, AppSpacing.sm),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }

  /// 一覧の代わりに出す一言（同期の前・見つからなかったときなど）
  Widget _buildListMessage(String message) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyMedium
            ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      ),
    );
  }

  /// 同期した一覧（Apple Watch・Garmin）。インポート済みが 1 件でもあれば上に絞り込みのチップを出し、
  /// 選んでいるあいだはインポート済みを一覧から外す。
  /// [itemName] は、全部が隠れたときの一言に使う（「ワークアウト」「アクティビティ」）
  List<Widget> _buildSyncedList<T>({
    required List<T> items,
    required GarminActivityData Function(T item) activityOf,
    required Widget Function(T item) buildTile,
    required String itemName,
  }) {
    bool isImported(T item) =>
        _savedGroupIds.contains(activityOf(item).generateGroupId());
    final importedCount = items.where(isImported).length;
    final visible = _hideImported
        ? items.where((item) => !isImported(item)).toList()
        : items;
    return [
      if (importedCount > 0) _buildHideImportedChip(importedCount),
      if (visible.isEmpty && importedCount > 0)
        _buildListMessage(
            '新しい$itemNameはありません（インポート済みの $importedCount 件を隠しています）'),
      for (final item in visible) buildTile(item),
    ];
  }

  /// 「インポート済みを隠す」の絞り込みのチップ（左端を下の一覧のカードに揃える）
  ///
  /// - デザイン定義書の「secondaryContainer：補助の操作（絞り込み）」に従い、Material 3 の
  ///   FilterChip の標準どおり、選んでいるときは secondaryContainer で塗って ✓ を付ける
  /// - 文字は定義書のチップの labelMedium（色は FilterChip の標準と同じく、状態で変える）
  /// - 見た目の高さは 32。タップできる範囲は定義書のとおり 48 のままにする
  Widget _buildHideImportedChip(int importedCount) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.xs, AppSpacing.lg, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: FilterChip(
          label: Text('インポート済みを隠す $importedCount 件'),
          labelStyle: theme.textTheme.labelMedium?.copyWith(
            color: _hideImported
                ? colorScheme.onSecondaryContainer
                : colorScheme.onSurfaceVariant,
          ),
          selected: _hideImported,
          onSelected: _setHideImported,
        ),
      ),
    );
  }

  /// 一覧の 1 件。ワークアウトとファイルで同じ形にする（種類・日時・距離と歩数）
  Widget _buildActivityCard({
    required GarminActivityData activity,
    required String title,
    required Widget trailing,
    bool enabled = true,
    bool? checked,
    VoidCallback? onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, 0),
      child: Semantics(
        checked: checked,
        child: Card.outlined(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            enabled: enabled,
            onTap: onTap,
            title: Text(title),
            subtitle: Text(
              '${activity.getFormattedDate()}\n'
              '${formatDistanceKm(activity.distance)}・${formatSteps(activity.steps)}'
              '${activity.isStepsEstimated ? '（推定）' : ''}',
            ),
            isThreeLine: true,
            trailing: trailing,
          ),
        ),
      ),
    );
  }

  /// 「Apple Watch と同期」タブ
  List<Widget> _buildAppleWatchTab() {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    return [
      _buildIntroCard(
        children: [
          Row(
            children: [
              const Icon(Icons.watch_rounded, size: 20),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text('ヘルスケアと同期', style: textTheme.titleMedium),
              ),
              Text(
                _isHealthKitConnected ? '接続済み' : '未接続',
                style: textTheme.labelMedium?.copyWith(
                  color: _isHealthKitConnected
                      ? context.appColors.success
                      : colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'ヘルスケアに保存された直近 30 日のワークアウトのうち、'
            'ルート付きのものを表示します。保存するものを選んでください',
            style: textTheme.bodyMedium
                ?.copyWith(color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.md),
          if (!_isHealthKitConnected)
            FilledButton.icon(
              key: _healthKitButtonKey,
              onPressed: _connectHealthKit,
              icon: const Icon(Icons.link_rounded),
              label: const Text('ヘルスケアと接続'),
              style: _wideButtonStyle,
            )
          else
            FilledButton.tonalIcon(
              key: _healthKitButtonKey,
              onPressed: _isSyncing || _isLoading ? null : _syncWorkouts,
              icon: _isSyncing && !_isAppending
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                    )
                  : const Icon(Icons.sync_rounded),
              label: Text(_isSyncing && !_isAppending ? '同期しています…' : 'データを同期'),
              style: _wideButtonStyle,
            ),
        ],
      ),
      if (_hasSynced && _syncedWorkouts.isEmpty)
        _buildListMessage(
          'ルート付きのワークアウトが見つかりませんでした。\n'
          '「設定 > ヘルスケア > データアクセスとデバイス」で、'
          'ワークアウトとワークアウトルートの読み取りが許可されているか確かめてください',
        )
      else if (!_hasSynced && _isHealthKitConnected)
        _buildListMessage('「データを同期」を押してください'),
      ..._buildSyncedList(
        items: _syncedWorkouts,
        activityOf: (workout) => workout.activity,
        buildTile: _buildSyncedWorkoutTile,
        itemName: 'ワークアウト',
      ),
      if (_hasSynced)
        _buildLoadEarlier(
          loadedFrom: _workoutsLoadedFrom,
          isAppending: _isSyncing && _isAppending,
          onPressed: _isSyncing || _isLoading ? null : _loadEarlierWorkouts,
        ),
      const SizedBox(height: AppSpacing.lg),
    ];
  }

  Widget _buildSyncedWorkoutTile(SmartwatchWorkout workout) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final activity = workout.activity;
    final isSaved = _savedGroupIds.contains(activity.generateGroupId());
    final isSelected = _isSelected(workout);

    return _buildActivityCard(
      activity: activity,
      title: '${activity.activityName}（${workout.sourceName}）',
      enabled: !isSaved,
      checked: isSaved ? null : isSelected,
      onTap: isSaved || _isLoading ? null : () => _toggleSyncedWorkout(workout),
      trailing: isSaved
          ? Text(
              'インポート済み',
              style: theme.textTheme.labelMedium
                  ?.copyWith(color: colorScheme.onSurfaceVariant),
            )
          : Icon(
              isSelected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              color: isSelected
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
            ),
    );
  }

  /// 「Garmin」タブ（キーを渡してビルドしたときだけ。#184）
  List<Widget> _buildGarminTab() {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    return [
      _buildIntroCard(
        children: [
          Row(
            children: [
              const Icon(Icons.watch_rounded, size: 20),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text('Garmin と同期', style: textTheme.titleMedium),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Garmin Connect に同期された直近 30 日のアクティビティのうち、'
            'ルートのあるものを表示します。保存するものを選んでください',
            style: textTheme.bodyMedium
                ?.copyWith(color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.md),
          FilledButton.tonalIcon(
            onPressed: _isGarminSyncing || _isLoading ? null : _syncGarmin,
            icon: _isGarminSyncing && !_isGarminAppending
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                  )
                : const Icon(Icons.sync_rounded),
            label: Text(_isGarminSyncing && !_isGarminAppending
                ? '同期しています…'
                : 'データを同期'),
            style: _wideButtonStyle,
          ),
        ],
      ),
      if (_hasGarminSynced && _garminActivities.isEmpty)
        _buildListMessage('ルートのあるアクティビティが見つかりませんでした')
      else if (!_hasGarminSynced)
        _buildListMessage('「データを同期」を押してください'),
      ..._buildSyncedList(
        items: _garminActivities,
        activityOf: (activity) => activity,
        buildTile: _buildGarminActivityTile,
        itemName: 'アクティビティ',
      ),
      if (_hasGarminSynced)
        _buildLoadEarlier(
          loadedFrom: _garminLoadedFrom,
          isAppending: _isGarminSyncing && _isGarminAppending,
          onPressed: _isGarminSyncing || _isLoading ? null : _loadEarlierGarmin,
        ),
      const SizedBox(height: AppSpacing.lg),
    ];
  }

  /// 同期した一覧（Apple Watch・Garmin）の下：読み込んだ期間と、さらに前の 30 日を足すボタン。
  /// [isAppending] は「さらに前」を読み込んでいる間。[onPressed] が null なら押せない
  Widget _buildLoadEarlier({
    required DateTime? loadedFrom,
    required bool isAppending,
    required VoidCallback? onPressed,
  }) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg, AppSpacing.md, AppSpacing.lg, 0),
      child: Column(
        children: [
          if (loadedFrom != null)
            Text(
              '${formatListDate(loadedFrom)} 以降を表示しています',
              style: theme.textTheme.labelMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          const SizedBox(height: AppSpacing.xs),
          TextButton.icon(
            onPressed: onPressed,
            icon: isAppending
                ? const SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                  )
                : const Icon(Icons.history_rounded),
            label: Text(isAppending ? '読み込んでいます…' : 'さらに前の 30 日を読み込む'),
          ),
        ],
      ),
    );
  }

  Widget _buildGarminActivityTile(GarminActivityData activity) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final groupId = activity.generateGroupId();
    final isSaved = _savedGroupIds.contains(groupId);
    final isSelected = _selectedGarminGroupIds.contains(groupId);

    return _buildActivityCard(
      activity: activity,
      title: '${activity.activityName}（Garmin）',
      enabled: !isSaved,
      checked: isSaved ? null : isSelected,
      onTap:
          isSaved || _isLoading ? null : () => _toggleGarminActivity(activity),
      trailing: isSaved
          ? Text(
              'インポート済み',
              style: theme.textTheme.labelMedium
                  ?.copyWith(color: colorScheme.onSurfaceVariant),
            )
          : Icon(
              isSelected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              color: isSelected
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
            ),
    );
  }

  /// 「ファイルをインポート」タブ
  List<Widget> _buildFileTab() {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    return [
      _buildIntroCard(
        children: [
          Text('ファイルをインポート', style: textTheme.titleMedium),
          const SizedBox(height: AppSpacing.sm),
          Text(
            '1. Garmin Connect からアクティビティをエクスポート\n'
            '   （.tcx / .fit / オリジナルの .zip に対応）\n'
            '2. 下のボタンからファイルを選択\n'
            '3. 身長が正しいか確認（下で変更可能）\n'
            '4. プレビュー後、保存ボタンで完了',
            style: textTheme.bodyMedium
                ?.copyWith(color: colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Text(
                '身長 ${_userHeightCm.toStringAsFixed(1)} cm',
                style: textTheme.titleSmall,
              ),
              IconButton(
                icon: const Icon(Icons.edit_rounded),
                tooltip: '身長を変える',
                onPressed: _showHeightInputDialog,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          FilledButton.tonalIcon(
            key: _fileButtonKey,
            onPressed: _isLoading ? null : _pickAndImportFile,
            icon: const Icon(Icons.folder_open_rounded),
            label: const Text('ファイルを選択'),
            style: _wideButtonStyle,
          ),
        ],
      ),

      // 読み込んだファイルのアクティビティ
      if (_importedActivities.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg, AppSpacing.md, AppSpacing.lg, 0),
          child: Text('保存するアクティビティ', style: textTheme.titleSmall),
        ),
        for (int i = 0; i < _importedActivities.length; i++)
          _buildImportedActivityCard(i),
        const SizedBox(height: AppSpacing.lg),
      ] else if (!_isLoading)
        _buildListMessage('ファイルを選択してください'),
    ];
  }

  Widget _buildImportedActivityCard(int index) {
    final activity = _importedActivities[index];
    return _buildActivityCard(
      activity: activity,
      title: activity.activityName,
      // 保存前のリストから外すだけで、データは消えないため error の色にはしない
      trailing: IconButton(
        icon: const Icon(Icons.close_rounded),
        tooltip: 'リストから外す',
        onPressed: _isLoading ? null : () => _removeActivity(index),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final saveCount = _activitiesToSave.length;

    final tabs = _tabs;
    final tabController = _tabController;
    final Widget content;
    if (!_isHealthKitChecked) {
      // ヘルスケアが使えるかを確かめている間（すぐ終わる）は何も出さない
      content = const SizedBox.shrink();
    } else if (tabController != null) {
      content = TabBarView(
        controller: tabController,
        children: [
          for (final tab in tabs) ListView(children: tab.build()),
        ],
      );
    } else {
      // ヘルスケアが使えない端末（Android など）は、ファイルのインポートだけ
      content = ListView(children: _buildFileTab());
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('軌跡のインポート'),
        // タブの中の一覧をスクロールしたときも、見出しの色を変える
        // （一覧はタブの中にあり、スクロールの知らせが 1 段深いため）
        notificationPredicate: (notification) =>
            notification.depth == (tabController != null ? 1 : 0),
        // インポート方法の切り替え（見出しの下に付けたタブ。左右のスワイプでも切り替わる）
        bottom: tabController != null
            ? TabBar(
                key: _tabBarKey,
                controller: tabController,
                tabs: [for (final tab in tabs) Tab(text: tab.label)],
              )
            : null,
      ),
      body: Column(
        children: [
          Expanded(child: content),

          // 保存ボタン（両タブで選んだものをまとめて保存）
          if (saveCount > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.sm),
              child: Column(
                children: [
                  FilledButton(
                    onPressed: _isLoading ? null : _saveAllActivities,
                    style: _wideButtonStyle,
                    child: _isLoading
                        ? const SizedBox(
                            height: 24,
                            width: 24,
                            child: CircularProgressIndicator.adaptive(),
                          )
                        : Text('$saveCount 件を保存'),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  TextButton(
                    onPressed: _isLoading ? null : _clearSelection,
                    child: const Text('選んだものを外す'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
