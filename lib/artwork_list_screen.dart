import 'dart:io';
import 'package:flutter/material.dart';
import 'artwork.dart';
import 'artwork_detail_screen.dart';
import 'artwork_store.dart';
import 'operation_log/operation_log.dart';
import 'theme/app_colors.dart';
import 'theme/app_spacing.dart';
import 'utils/display_format.dart';
import 'widgets/artwork_delete_dialog.dart';

/// ギャラリー：保存した作品を 2 列で並べる
class ArtworkListScreen extends StatefulWidget {
  const ArtworkListScreen({super.key, this.onOpenCreation});

  /// 作品が無いときの「軌跡から作品を作る」で、作品の制作のタブに移る
  final VoidCallback? onOpenCreation;

  @override
  State<ArtworkListScreen> createState() => _ArtworkListScreenState();
}

class _ArtworkListScreenState extends State<ArtworkListScreen> {
  /// 作品（新しい順。読み込み中は null）
  List<Artwork>? artworks;

  /// 作品画像（作品 ID → 端末内のファイル）。スクロールのたびに読み直さないよう覚えておく
  final Map<String, Future<File?>> _images = {};

  @override
  void initState() {
    super.initState();
    _loadArtworks();
  }

  // 作品を読み込む（起動時にサーバーから読み込んだ一覧を使う）
  Future<void> _loadArtworks() async {
    List<Artwork> loaded;
    try {
      loaded = await ArtworkStore.loadAll();
    } catch (e) {
      print('❌ 作品の読み込みエラー: $e');
      loaded = [];
    }
    if (!mounted) return;
    setState(() {
      artworks = loaded;
    });
  }

  // 作品画像（端末内になければ Firestore から取得する）
  Future<File?> _imageOf(Artwork artwork) =>
      _images[artwork.id] ??= ArtworkStore.loadImage(artwork.id);

  /// 作品詳細を開く。作品詳細のメニューで削除を選んだときは、戻ってから削除する
  Future<void> _openArtwork(Artwork artwork) async {
    final deleteRequested = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (context) => ArtworkDetailScreen(artwork: artwork),
      ),
    );
    if (deleteRequested == true && mounted) await _deleteArtwork(artwork);
  }

  // 削除してよいかを確認してから、作品を削除する
  Future<void> _confirmDeleteArtwork(Artwork artwork) async {
    if (!await confirmArtworkDelete(context) || !mounted) return;
    await _deleteArtwork(artwork);
  }

  // 作品を削除する
  // （作品画像と、共有していれば共有データも消える。作品に使っていた軌跡は軌跡リストに戻る）
  Future<void> _deleteArtwork(Artwork artwork) async {
    try {
      // 一覧を読んだ後に作品詳細で共有・停止していることがあるため、最新の共有の状態で消す
      // （古いままだと、共有ページが消えずに残ることがある）
      final latest = await ArtworkStore.get(artwork.id) ?? artwork;
      await ArtworkStore.delete(latest);
      // 操作の記録（消すと Firestore に作品が残らないため。その作品の所に残す）
      OperationLog.log(artwork.id, OperationEvent.artworkDeleted);

      if (!mounted) return;
      setState(() {
        artworks?.removeWhere((a) => a.id == artwork.id);
        _images.remove(artwork.id);
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('作品を削除しました')),
      );
    } catch (e) {
      debugPrint('❌ 作品の削除に失敗: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('作品を削除できませんでした。もう一度お試しください。')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final artworks = this.artworks;
    return Scaffold(
      appBar: AppBar(
        title: const Text('ギャラリー'),
      ),
      body: artworks == null
          ? const Center(child: CircularProgressIndicator.adaptive())
          : artworks.isEmpty
              ? _buildEmptyState()
              : GridView.builder(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: AppSpacing.lg,
                    mainAxisSpacing: AppSpacing.lg,
                    // 作品画像の下に、作品名と補足（3 行）が入る高さ
                    childAspectRatio: 0.7,
                  ),
                  itemCount: artworks.length,
                  itemBuilder: (context, index) =>
                      _buildArtworkCard(artworks[index]),
                ),
    );
  }

  /// 作品が無いとき（定義書の「空の状態」：アイコン＋一言＋次の操作のボタン）
  Widget _buildEmptyState() {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final onOpenCreation = widget.onOpenCreation;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.collections_rounded,
                size: 64, color: colorScheme.onSurfaceVariant),
            const SizedBox(height: AppSpacing.lg),
            Text('作品はまだありません', style: textTheme.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            Text(
              '作品の制作で軌跡をキャンバスに並べて保存すると、ここに並びます',
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium
                  ?.copyWith(color: colorScheme.onSurfaceVariant),
            ),
            if (onOpenCreation != null) ...[
              const SizedBox(height: AppSpacing.xl),
              FilledButton.icon(
                onPressed: onOpenCreation,
                icon: const Icon(Icons.brush_rounded),
                label: const Text('軌跡から作品を作る'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 作品のカード：作品画像（全体が見えるように）＋作品名＋補足
  Widget _buildArtworkCard(Artwork artwork) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    // 補足：ストローク数・歩数・距離を 1 行ずつ
    final details = [
      '${artwork.strokes.length} ストローク',
      formatSteps(artwork.totalSteps),
      formatDistanceKm(artwork.totalDistanceKm),
    ];

    return Semantics(
      onLongPressHint: '作品を削除',
      child: Card.outlined(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openArtwork(artwork),
          // 長押しで削除（確認のダイアログを挟む）
          onLongPress: () => _confirmDeleteArtwork(artwork),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _buildImage(artwork)),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      artwork.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleSmall,
                    ),
                    for (final detail in details)
                      Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall
                            ?.copyWith(color: colorScheme.onSurfaceVariant),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // 作品画像（取得中・取得できない場合は代わりの表示）
  Widget _buildImage(Artwork artwork) {
    final colorScheme = Theme.of(context).colorScheme;
    return FutureBuilder<File?>(
      future: _imageOf(artwork),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator.adaptive());
        }
        final imageFile = snapshot.data;
        if (imageFile == null) {
          return ColoredBox(
            color: colorScheme.surfaceContainerHighest,
            child: Center(
              child: Icon(Icons.image_not_supported_rounded,
                  color: colorScheme.onSurfaceVariant),
            ),
          );
        }
        // 作品の全体が見えるように縮め、余白はキャンバスの色にする
        return ColoredBox(
          color: context.appColors.canvasBackground,
          child: Image.file(imageFile, fit: BoxFit.contain),
        );
      },
    );
  }
}
