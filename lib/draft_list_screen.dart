import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'draft_store.dart';
import 'operation_log/operation_log.dart';
import 'theme/app_spacing.dart';
import 'utils/canvas_scale.dart';
import 'widgets/adaptive_dialog_action.dart';

class DraftListScreen extends StatelessWidget {
  final Function(Map<String, dynamic>) onDraftSelected;

  const DraftListScreen({super.key, required this.onDraftSelected});

  /// 下書きを削除する前に確かめる（削除すると元に戻せないため）
  Future<bool> _confirmDelete(BuildContext context) async {
    final confirmed = await showAdaptiveDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog.adaptive(
        title: const Text('下書きを削除しますか？'),
        content: const Text('削除した下書きは元に戻せません。'),
        actions: [
          adaptiveDialogAction(
            context: dialogContext,
            label: 'キャンセル',
            onPressed: () => Navigator.pop(dialogContext, false),
          ),
          adaptiveDialogAction(
            context: dialogContext,
            label: '削除',
            isDestructive: true,
            onPressed: () => Navigator.pop(dialogContext, true),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('下書き一覧'),
      ),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: DraftStore.loadAll(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator.adaptive());
          }

          final drafts = snapshot.data!;
          return ListView.builder(
            itemCount: drafts.length,
            itemBuilder: (context, index) {
              final draft = drafts[index];
              final savedAt = DraftStore.savedAtOf(draft);
              final timestamp = savedAt == null
                  ? '日時不明'
                  : DateFormat('yyyy/MM/dd HH:mm').format(savedAt);
              // 下書きは保存時のスケールで再開されるため、一覧でも分かるようにする
              final scale = (draft['scaleBarDistance'] as num?)?.toDouble();

              return Dismissible(
                key: ValueKey(draft['draftId']),
                direction: DismissDirection.endToStart,
                background: Container(
                  color: colorScheme.error,
                  alignment: Alignment.centerRight,
                  padding:
                      const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
                  child: Icon(Icons.delete_rounded, color: colorScheme.onError),
                ),
                confirmDismiss: (_) => _confirmDelete(context),
                onDismissed: (direction) async {
                  String message = '下書きを削除しました';
                  try {
                    await DraftStore.delete(draft['draftId'] as String);
                    // 操作の記録: 消した下書きの作品の所に残す（この版より前に保存した
                    // 下書きには作品 ID が無いため、残さない）
                    final artworkId = draft['artworkId'];
                    if (artworkId is String) {
                      OperationLog.log(artworkId, OperationEvent.draftDeleted,
                          {'draftId': draft['draftId'], 'from': 'draftList'});
                    }
                  } catch (e) {
                    message = '下書きを削除できませんでした。もう一度お試しください。';
                  }
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(message)),
                  );
                },
                child: ListTile(
                  title: Text('下書き ${index + 1}'),
                  subtitle: Text(scale == null
                      ? timestamp
                      : '$timestamp\nスケール ${CanvasScale.format(scale)}'),
                  isThreeLine: scale != null,
                  onTap: () {
                    onDraftSelected(draft);
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }
}
