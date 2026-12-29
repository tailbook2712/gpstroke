import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:walk_tracker_app/auth_service.dart';
import 'package:walk_tracker_app/home_shell.dart';
import 'package:walk_tracker_app/login_screen.dart';
import 'package:walk_tracker_app/onboarding_screen.dart';
import 'package:walk_tracker_app/operation_log/operation_log.dart';
import 'package:walk_tracker_app/route_service.dart';
import 'package:walk_tracker_app/theme/app_theme.dart';
import 'package:walk_tracker_app/walking_tracker_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 環境変数を読み込み（ファイルなくても続行）
  try {
    await dotenv.load(fileName: ".env");
    print('✓ .env ファイルを読み込みました');
  } catch (e) {
    print('⚠ .env ファイルが見つかりません（ファイルなしで続行します）');
  }

  // RouteService の初期化
  RouteService.initializeApiKey();

  // Firebase初期化
  await Firebase.initializeApp();

  // 軌跡・下書きは Firestore の端末内キャッシュを手元のデータとして使う
  // （TrajectoryStore）。既定の上限（100 MB）を超えると、しばらく使っていない
  // ものからキャッシュが消され、オフラインで読めなくなるため、上限をなくす
  FirebaseFirestore.instance.settings = const Settings(
    persistenceEnabled: true,
    cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
  );

  // 操作の記録に付けるアプリの版を読み込んでおく（待たない）
  OperationLog.prepare();

  final showOnboarding = !(await hasShownOnboarding());

  runApp(MyApp(showOnboarding: showOnboarding));
}

class MyApp extends StatelessWidget {
  final bool showOnboarding;

  const MyApp({super.key, required this.showOnboarding});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GPStroke',
      // 色・文字・形はデザイン定義書に沿ったテーマから読む
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      // ライトとダークは端末の設定に従う（デザイン定義書の「ダークモード」）。
      // 作品の色（キャンバス・軌跡・スライドショー）は、どちらでも変わらない
      themeMode: ThemeMode.system,
      // アプリの言語は日本語。Material の部品の文言（戻る・コピーなど）を日本語にし、
      // Android で漢字が中国語の字形で表示されないようにする
      locale: const Locale('ja'),
      supportedLocales: const [Locale('ja')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      // 記録画面が他画面に覆われたかを検知し、不要な位置情報利用を止めるため
      navigatorObservers: [appRouteObserver],
      home: _RootScreen(showOnboarding: showOnboarding),
    );
  }
}

class _RootScreen extends StatefulWidget {
  final bool showOnboarding;

  const _RootScreen({required this.showOnboarding});

  @override
  State<_RootScreen> createState() => _RootScreenState();
}

class _RootScreenState extends State<_RootScreen> {
  late bool _showOnboarding;

  @override
  void initState() {
    super.initState();
    _showOnboarding = widget.showOnboarding;
  }

  @override
  Widget build(BuildContext context) {
    if (_showOnboarding) {
      return OnboardingScreen(
        onFinished: () {
          setState(() => _showOnboarding = false);
        },
      );
    }
    return AuthGate();
  }
}

/// 認証状態に応じてログイン画面またはホーム画面を表示するゲート
class AuthGate extends StatelessWidget {
  final AuthService _authService = AuthService();

  AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: _authService.authStateChanges,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (snapshot.hasData) {
          return const HomeShell();
        }

        return const LoginScreen();
      },
    );
  }
}
