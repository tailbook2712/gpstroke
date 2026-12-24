import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 共有中の作品のシートに出す、共有リンクの行（#187）
///
/// 行のどこをタップしてもリンクをコピーし、[onCopied] を呼ぶ。
/// リンクは省略せずに出す（折り返す）
class ShareLinkTile extends StatelessWidget {
  const ShareLinkTile({super.key, required this.url, required this.onCopied});

  final String url;

  /// コピーしたあとに呼ぶ（シートを閉じて、スナックバーで知らせるなど）
  final VoidCallback onCopied;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.link_rounded),
      title: Text(url),
      trailing: const Icon(Icons.copy_rounded),
      onTap: () async {
        await Clipboard.setData(ClipboardData(text: url));
        onCopied();
      },
    );
  }
}
