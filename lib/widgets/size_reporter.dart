import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// 子の大きさが決まったとき・変わったときに [onSizeChanged] で知らせる
///
/// 地図などの上に重ねたパネルの高さを測り、その分だけ地図の余白を空けるのに使う。
/// 大きさはレイアウトの途中で分かるが、その場では setState できないため、
/// フレームの描画が終わってから知らせる
class SizeReporter extends SingleChildRenderObjectWidget {
  const SizeReporter({super.key, required this.onSizeChanged, super.child});

  final ValueChanged<Size> onSizeChanged;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSizeReporter(onSizeChanged);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderSizeReporter).onSizeChanged = onSizeChanged;
  }
}

class _RenderSizeReporter extends RenderProxyBox {
  _RenderSizeReporter(this.onSizeChanged);

  ValueChanged<Size> onSizeChanged;
  Size? _reportedSize;

  @override
  void performLayout() {
    super.performLayout();
    final newSize = size;
    if (newSize == _reportedSize) return;
    _reportedSize = newSize;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // 知らせる前に画面から外れていたら、何もしない
      if (attached) onSizeChanged(newSize);
    });
  }
}
