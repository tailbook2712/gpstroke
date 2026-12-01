import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'theme/app_spacing.dart';
import 'theme/app_theme.dart';

const _kOnboardingShownKey = 'onboarding_shown';

Future<bool> hasShownOnboarding() async {
  final prefs = await SharedPreferences.getInstance();
  return prefs.getBool(_kOnboardingShownKey) ?? false;
}

Future<void> markOnboardingShown() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool(_kOnboardingShownKey, true);
}

class _TrajectoryIconPainter extends CustomPainter {
  final Color color;
  const _TrajectoryIconPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path();
    path.moveTo(size.width * 0.15, size.height * 0.85);
    path.cubicTo(size.width * 0.1, size.height * 0.55, size.width * 0.4,
        size.height * 0.65, size.width * 0.35, size.height * 0.35);
    path.cubicTo(size.width * 0.3, size.height * 0.15, size.width * 0.55,
        size.height * 0.1, size.width * 0.5, size.height * 0.3);
    path.cubicTo(size.width * 0.45, size.height * 0.5, size.width * 0.7,
        size.height * 0.55, size.width * 0.65, size.height * 0.25);
    path.cubicTo(size.width * 0.6, size.height * 0.05, size.width * 0.85,
        size.height * 0.15, size.width * 0.85, size.height * 0.4);
    path.cubicTo(size.width * 0.85, size.height * 0.6, size.width * 0.75,
        size.height * 0.75, size.width * 0.9, size.height * 0.85);
    canvas.drawPath(path, paint);

    final startPaint = Paint()
      ..color = color.withValues(alpha: 0.9)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(
        Offset(size.width * 0.15, size.height * 0.85), 5, startPaint);

    final endPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    canvas.drawCircle(
        Offset(size.width * 0.9, size.height * 0.85), 6, endPaint);
    canvas.drawCircle(
        Offset(size.width * 0.9, size.height * 0.85),
        10,
        Paint()
          ..color = color.withValues(alpha: 0.3)
          ..style = PaintingStyle.fill);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _SlideData {
  final String title;
  final String description;
  final String? imagePath;
  final bool showSkip;

  const _SlideData({
    required this.title,
    required this.description,
    this.imagePath,
    required this.showSkip,
  });
}

const _slides = [
  _SlideData(
    title: 'ようこそ',
    description: '軌跡を組み合わせて、\n一つの作品を作り上げよう',
    imagePath: null,
    showSkip: false,
  ),
  _SlideData(
    title: '軌跡の記録',
    description: '外に出て、移動の軌跡を\nストロークとして記録しよう',
    imagePath: 'assets/images/onboarding_mock1.png',
    showSkip: true,
  ),
  _SlideData(
    title: '作品の制作',
    description: '複数の軌跡を組み合わせて\n作品を作ろう',
    imagePath: 'assets/images/onboarding_mock2.png',
    showSkip: true,
  ),
  _SlideData(
    title: '作品の閲覧',
    description: '作品を保存して、\nいつでも振り返ろう',
    imagePath: 'assets/images/onboarding_mock3.png',
    showSkip: true,
  ),
];

class OnboardingScreen extends StatefulWidget {
  final VoidCallback onFinished;

  const OnboardingScreen({super.key, required this.onFinished});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _controller = PageController();
  int _currentPage = 0;

  bool get _isLastPage => _currentPage == _slides.length - 1;

  void _goToNext() {
    if (!_isLastPage) {
      _controller.nextPage(
        duration: Durations.medium2,
        curve: Easing.standard,
      );
    } else {
      _finish();
    }
  }

  void _finish() async {
    await markOnboardingShown();
    widget.onFinished();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('GPStrokeの使い方'),
        actions: [
          if (_slides[_currentPage].showSkip)
            TextButton(
              onPressed: _finish,
              style: TextButton.styleFrom(
                  foregroundColor: colorScheme.onSurfaceVariant),
              child: const Text('スキップ'),
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: PageView.builder(
              controller: _controller,
              itemCount: _slides.length,
              onPageChanged: (index) {
                setState(() => _currentPage = index);
              },
              itemBuilder: (context, index) {
                return _SlidePage(data: _slides[index]);
              },
            ),
          ),
          _PageIndicator(count: _slides.length, current: _currentPage),
          const SizedBox(height: AppSpacing.lg),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxl),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _goToNext,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  textStyle: textTheme.titleMedium,
                ),
                child: Text(_isLastPage ? 'はじめる' : '次へ'),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xxl + AppSpacing.sm),
        ],
      ),
    );
  }
}

class _SlidePage extends StatelessWidget {
  final _SlideData data;

  const _SlidePage({required this.data});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (data.imagePath == null) ...[
            _AppIconWidget(),
          ] else ...[
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
                child: Image.asset(
                  data.imagePath!,
                  fit: BoxFit.contain,
                ),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.xxl),
          Text(
            data.title,
            style: textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.bold,
              color: colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Text(
            data.description,
            textAlign: TextAlign.center,
            style: textTheme.bodyLarge?.copyWith(
              color: colorScheme.onSurfaceVariant,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }
}

class _AppIconWidget extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 140,
      height: 140,
      // アプリの顔にあたる見た目（ロゴとアプリアイコンが決まるまで）
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: AppTheme.brandGradientColors,
        ),
        // アプリアイコンの角の丸み（ロゴとアプリアイコンが決まるまでの仮）
        borderRadius: BorderRadius.circular(32),
        boxShadow: [
          BoxShadow(
            color: AppTheme.seed.withValues(alpha: 0.35),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: const CustomPaint(
        painter: _TrajectoryIconPainter(color: AppTheme.onBrand),
      ),
    );
  }
}

class _PageIndicator extends StatelessWidget {
  final int count;
  final int current;

  const _PageIndicator({required this.count, required this.current});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(count, (index) {
        final isActive = index == current;
        return AnimatedContainer(
          duration: Durations.medium1,
          margin: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          width: isActive ? 20 : 8,
          height: 8,
          decoration: BoxDecoration(
            color:
                isActive ? colorScheme.primary : colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(AppRadius.extraSmall),
          ),
        );
      }),
    );
  }
}
