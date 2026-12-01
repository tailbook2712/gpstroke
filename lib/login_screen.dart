import 'package:flutter/material.dart';
import 'auth_service.dart';
import 'theme/app_spacing.dart';
import 'theme/app_theme.dart';
import 'widgets/google_sign_in_button.dart';

/// 軌跡アイコンを描画するカスタムペインター
class _TrajectoryIconPainter extends CustomPainter {
  final Color color;
  _TrajectoryIconPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path();
    // 軌跡を模した曲線パス
    path.moveTo(size.width * 0.15, size.height * 0.85);
    path.cubicTo(
      size.width * 0.1,
      size.height * 0.55,
      size.width * 0.4,
      size.height * 0.65,
      size.width * 0.35,
      size.height * 0.35,
    );
    path.cubicTo(
      size.width * 0.3,
      size.height * 0.15,
      size.width * 0.55,
      size.height * 0.1,
      size.width * 0.5,
      size.height * 0.3,
    );
    path.cubicTo(
      size.width * 0.45,
      size.height * 0.5,
      size.width * 0.7,
      size.height * 0.55,
      size.width * 0.65,
      size.height * 0.25,
    );
    path.cubicTo(
      size.width * 0.6,
      size.height * 0.05,
      size.width * 0.85,
      size.height * 0.15,
      size.width * 0.85,
      size.height * 0.4,
    );
    path.cubicTo(
      size.width * 0.85,
      size.height * 0.6,
      size.width * 0.75,
      size.height * 0.75,
      size.width * 0.9,
      size.height * 0.85,
    );

    canvas.drawPath(path, paint);

    // 始点マーカー
    final startPaint = Paint()
      ..color = color.withValues(alpha: 0.9)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(
      Offset(size.width * 0.15, size.height * 0.85),
      5,
      startPaint,
    );

    // 終点マーカー（現在地風）
    final endPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    canvas.drawCircle(
      Offset(size.width * 0.9, size.height * 0.85),
      6,
      endPaint,
    );
    final endRing = Paint()
      ..color = color.withValues(alpha: 0.3)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(
      Offset(size.width * 0.9, size.height * 0.85),
      10,
      endRing,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// ログイン画面（Googleアカウントでサインイン）
class LoginScreen extends StatefulWidget {
  const LoginScreen({Key? key}) : super(key: key);

  @override
  _LoginScreenState createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final AuthService _authService = AuthService();
  bool _isLoading = false;

  Future<void> _handleGoogleSignIn() async {
    setState(() {
      _isLoading = true;
    });

    try {
      final user = await _authService.signInWithGoogle();
      if (user == null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('サインインをキャンセルしました')),
        );
      }
      // サインイン成功時は authStateChanges により自動的にホーム画面に遷移
    } catch (e) {
      debugPrint('サインインのエラー: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('サインインできませんでした。通信環境を確かめて、もう一度お試しください。')),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      body: Container(
        // アプリの顔にあたる見た目（ロゴとアプリアイコンが決まるまで）
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: AppTheme.brandGradientColors,
          ),
        ),
        child: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxl),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // 軌跡を模したアプリアイコン
                  CustomPaint(
                    size: const Size(120, 120),
                    painter: _TrajectoryIconPainter(color: AppTheme.onBrand),
                  ),
                  const SizedBox(height: AppSpacing.xxl),
                  // アプリ名
                  Text(
                    'GPStroke',
                    style: textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: AppTheme.onBrand,
                      letterSpacing: 2.0,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xxl * 2),
                  // Googleサインインボタン
                  _isLoading
                      ? const CircularProgressIndicator.adaptive(
                          valueColor:
                              AlwaysStoppedAnimation<Color>(AppTheme.onBrand),
                        )
                      : SizedBox(
                          width: double.infinity,
                          child: GoogleSignInButton(
                            onPressed: _handleGoogleSignIn,
                          ),
                        ),
                  const SizedBox(height: AppSpacing.xl),
                  Text(
                    'ログインすると軌跡や作品がアカウントに保存されます',
                    textAlign: TextAlign.center,
                    style:
                        textTheme.bodySmall?.copyWith(color: AppTheme.onBrand),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
