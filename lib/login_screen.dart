import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'auth_service.dart';
import 'theme/app_spacing.dart';
import 'theme/app_theme.dart';
import 'utils/auth_messages.dart';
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

/// ログイン画面（Google、またはメールアドレスとパスワードでログイン）
///
/// 「新規登録」で登録画面を開く。ログインすると、AuthGate がホームに切り替える
class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      const _AuthScreen(isRegistration: false);
}

/// 登録画面（Google、またはメールアドレスとパスワードでアカウントを作成）
///
/// ログイン画面から開く。左上の戻る・「ログイン」・左端からのスワイプで、ログイン画面に戻る
class RegisterScreen extends StatelessWidget {
  const RegisterScreen({super.key});

  @override
  Widget build(BuildContext context) => const _AuthScreen(isRegistration: true);
}

/// ログイン画面と登録画面の中身（見出しとボタンの文言、パスワードの決まりだけが違う）
class _AuthScreen extends StatefulWidget {
  const _AuthScreen({required this.isRegistration});

  final bool isRegistration;

  @override
  State<_AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<_AuthScreen> {
  final AuthService _authService = AuthService();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();

  // Google・メールアドレスのどちらでログインしている途中か
  bool _isGoogleLoading = false;
  bool _isEmailLoading = false;
  bool get _isLoading => _isGoogleLoading || _isEmailLoading;

  bool _isPasswordVisible = false;

  // 入力欄の下に出す文言（問題が無ければ null）
  String? _emailError;
  String? _passwordError;

  bool get _isRegistration => widget.isRegistration;
  String get _title => _isRegistration ? 'アカウント作成' : 'ログイン';

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  /// ログイン（登録）できたら、上に重ねた登録画面を閉じる
  /// （いちばん下のログイン画面は、AuthGate がホームに切り替える）
  void _closeAfterSignIn() {
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _handleGoogleSignIn() async {
    setState(() => _isGoogleLoading = true);
    try {
      final user = await _authService.signInWithGoogle();
      if (user == null) {
        _showSnackBar('ログインをキャンセルしました');
        return;
      }
      _closeAfterSignIn();
    } catch (e) {
      debugPrint('Google でのログインのエラー: $e');
      _showSnackBar('ログインできませんでした。通信環境を確かめて、もう一度お試しください。');
    } finally {
      if (mounted) setState(() => _isGoogleLoading = false);
    }
  }

  /// メールアドレスとパスワードでログイン（登録画面では、アカウントを作成）
  Future<void> _submit() async {
    final email = _emailController.text;
    final password = _passwordController.text;
    final emailError = validateEmail(email);
    final passwordError =
        validatePassword(password, isRegistration: _isRegistration);
    setState(() {
      _emailError = emailError;
      _passwordError = passwordError;
    });
    if (emailError != null || passwordError != null) return;

    FocusScope.of(context).unfocus();
    setState(() => _isEmailLoading = true);
    try {
      if (_isRegistration) {
        await _authService.registerWithEmail(email, password);
        _showSnackBar('アカウントを作成しました');
      } else {
        await _authService.signInWithEmail(email, password);
      }
      _closeAfterSignIn();
    } on FirebaseAuthException catch (e) {
      debugPrint('メールアドレスでの$_titleのエラー: ${e.code}');
      final failure = authFailureOf(e.code, isRegistration: _isRegistration);
      if (!mounted) return;
      switch (failure.field) {
        case AuthField.email:
          setState(() => _emailError = failure.message);
        case AuthField.password:
          setState(() => _passwordError = failure.message);
        case null:
          _showSnackBar(failure.message);
      }
    } catch (e) {
      debugPrint('メールアドレスでの$_titleのエラー: $e');
      _showSnackBar(authFailureOf('', isRegistration: _isRegistration).message);
    } finally {
      if (mounted) setState(() => _isEmailLoading = false);
    }
  }

  /// パスワードを忘れたとき：再設定のリンクをメールで送る
  ///
  /// 入力欄があるため、iOS でも Material のダイアログにする（作品名の入力と同じ）
  Future<void> _showPasswordResetDialog() async {
    final controller =
        TextEditingController(text: _emailController.text.trim());
    String? errorText;

    final email = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('パスワードを再設定'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('登録したメールアドレスに、パスワードを再設定するためのリンクを送ります。'),
              const SizedBox(height: AppSpacing.lg),
              TextField(
                controller: controller,
                autofocus: true,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                autofillHints: const [AutofillHints.email],
                decoration: InputDecoration(
                  labelText: 'メールアドレス',
                  errorText: errorText,
                  errorMaxLines: 2,
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('キャンセル'),
            ),
            TextButton(
              onPressed: () {
                final error = validateEmail(controller.text);
                if (error != null) {
                  setDialogState(() => errorText = error);
                  return;
                }
                Navigator.pop(dialogContext, controller.text.trim());
              },
              child: const Text('送る'),
            ),
          ],
        ),
      ),
    );
    // ダイアログの閉じるアニメーション中も参照されるため controller は dispose しない
    if (email == null || !mounted) return;

    const sentMessage = '再設定のメールを送りました。届かないときは、メールアドレスを確かめてください。';
    try {
      await _authService.sendPasswordResetEmail(email);
      _showSnackBar(sentMessage);
    } on FirebaseAuthException catch (e) {
      debugPrint('パスワードの再設定のエラー: ${e.code}');
      _showSnackBar(switch (e.code) {
        // 登録の有無を知らせないため、送ったときと同じ文言にする
        'user-not-found' => sentMessage,
        'network-request-failed' ||
        'too-many-requests' =>
          authFailureOf(e.code, isRegistration: false).message,
        _ => 'メールを送れませんでした。メールアドレスを確かめて、もう一度お試しください。',
      });
    } catch (e) {
      debugPrint('パスワードの再設定のエラー: $e');
      _showSnackBar('メールを送れませんでした。通信環境を確かめて、もう一度お試しください。');
    }
  }

  void _openRegister() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (context) => const RegisterScreen()),
    );
  }

  void _backToLogin() => Navigator.of(context).maybePop();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final noteStyle =
        textTheme.bodyMedium?.copyWith(color: colorScheme.onSurfaceVariant);

    return Scaffold(
      // 登録画面はログイン画面の上に重ねるので、左上に戻るを出す
      appBar: _isRegistration ? AppBar() : null,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Center(child: _AppIcon()),
                    const SizedBox(height: AppSpacing.lg),
                    Text(
                      _title,
                      textAlign: TextAlign.center,
                      style: textTheme.headlineSmall,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      '軌跡や作品は、アカウントに保存されます',
                      textAlign: TextAlign.center,
                      style: noteStyle,
                    ),
                    const SizedBox(height: AppSpacing.xl),
                    GoogleSignInButton(
                      onPressed: _isLoading ? null : _handleGoogleSignIn,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    const _OrDivider(),
                    const SizedBox(height: AppSpacing.lg),
                    TextField(
                      controller: _emailController,
                      enabled: !_isLoading,
                      keyboardType: TextInputType.emailAddress,
                      textInputAction: TextInputAction.next,
                      autocorrect: false,
                      autofillHints: const [AutofillHints.email],
                      onChanged: (_) {
                        if (_emailError != null) {
                          setState(() => _emailError = null);
                        }
                      },
                      decoration: InputDecoration(
                        labelText: 'メールアドレス',
                        // 正しくない値は、入力欄の下に出す（定義書の「文字の入力」）
                        errorText: _emailError,
                        errorMaxLines: 3,
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    TextField(
                      controller: _passwordController,
                      enabled: !_isLoading,
                      obscureText: !_isPasswordVisible,
                      textInputAction: TextInputAction.done,
                      autocorrect: false,
                      enableSuggestions: false,
                      autofillHints: [
                        _isRegistration
                            ? AutofillHints.newPassword
                            : AutofillHints.password,
                      ],
                      onChanged: (_) {
                        if (_passwordError != null) {
                          setState(() => _passwordError = null);
                        }
                      },
                      onSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: 'パスワード',
                        helperText:
                            _isRegistration ? '$minPasswordLength 文字以上' : null,
                        errorText: _passwordError,
                        errorMaxLines: 3,
                        border: const OutlineInputBorder(),
                        suffixIcon: IconButton(
                          tooltip:
                              _isPasswordVisible ? 'パスワードを隠す' : 'パスワードを表示する',
                          icon: Icon(_isPasswordVisible
                              ? Icons.visibility_off_rounded
                              : Icons.visibility_rounded),
                          onPressed: () => setState(
                              () => _isPasswordVisible = !_isPasswordVisible),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    FilledButton(
                      onPressed: _isLoading ? null : _submit,
                      style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(48)),
                      child: _isEmailLoading
                          ? const SizedBox.square(
                              dimension: 24,
                              child: CircularProgressIndicator.adaptive(),
                            )
                          : Text(_title),
                    ),
                    if (!_isRegistration) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Center(
                        child: TextButton(
                          onPressed:
                              _isLoading ? null : _showPasswordResetDialog,
                          child: const Text('パスワードを忘れた場合'),
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.lg),
                    // ログイン画面と登録画面を行き来する
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          _isRegistration
                              ? 'すでにアカウントをお持ちですか？'
                              : 'アカウントをお持ちでないですか？',
                          style: noteStyle,
                        ),
                        TextButton(
                          onPressed: _isLoading
                              ? null
                              : (_isRegistration
                                  ? _backToLogin
                                  : _openRegister),
                          child: Text(_isRegistration ? 'ログイン' : '新規登録'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 上に出すアプリのアイコン
///
/// アプリの顔のグラデーションは、このアイコンだけに使う（背景に使うと入力欄が読みにくいため）。
/// 形はオンボーディングのアイコンと同じ（ロゴとアプリアイコンが決まるまでの仮）
class _AppIcon extends StatelessWidget {
  const _AppIcon();

  static const double _size = 96;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: _size,
      height: _size,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: AppTheme.brandGradientColors,
        ),
        // 角の丸みは、オンボーディングのアイコン（140 で 32）と同じ割合
        borderRadius: BorderRadius.circular(_size * 32 / 140),
      ),
      child: CustomPaint(
        painter: _TrajectoryIconPainter(color: AppTheme.onBrand),
      ),
    );
  }
}

/// Google でのログインと、メールアドレスでのログインの間の区切り
class _OrDivider extends StatelessWidget {
  const _OrDivider();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        const Expanded(child: Divider()),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Text(
            'または',
            style: theme.textTheme.labelMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
        const Expanded(child: Divider()),
      ],
    );
  }
}
