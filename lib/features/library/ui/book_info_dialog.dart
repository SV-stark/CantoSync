import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:fluent_ui/fluent_ui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:canto_sync/core/services/playback_sync_service.dart';
import 'package:canto_sync/core/utils/format_duration.dart';
import 'package:canto_sync/features/library/data/book.dart';
import 'package:canto_sync/features/library/data/library_service.dart';
import 'package:canto_sync/features/library/ui/metadata_editor.dart';

class BookInfoDialog extends ConsumerStatefulWidget {
  const BookInfoDialog({super.key, required this.book});
  final Book book;

  @override
  ConsumerState<BookInfoDialog> createState() => _BookInfoDialogState();
}

class _BookInfoDialogState extends ConsumerState<BookInfoDialog> {
  Book? _updatedBook;
  bool _isReloadingMetadata = false;

  Book get _book => _updatedBook ?? widget.book;

  String _formatDuration(double? seconds) => formatDurationVerbose(seconds);

  Future<void> _reloadMetadataFromFile() async {
    final path = _book.path;
    if (path == null || _isReloadingMetadata) return;
    setState(() => _isReloadingMetadata = true);
    try {
      final refreshed = await ref
          .read(libraryServiceProvider)
          .reloadBookMetadata(path);
      if (!mounted) return;
      if (refreshed != null) {
        setState(() => _updatedBook = refreshed);
      }
      displayInfoBar(
        context,
        builder: (context, close) => InfoBar(
          title: const Text('Metadata Reloaded'),
          content: const Text(
            'Imported latest embedded metadata and artwork from file.',
          ),
          severity: InfoBarSeverity.success,
          onClose: close,
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isReloadingMetadata = false);
      }
    }
  }

  Future<void> _pickNewCover() async {
    final result = await FilePicker.pickFiles(type: FileType.image);

    if (result.isNotEmpty && result.first.path != null) {
      if (!mounted) return;
      await ref
          .read(libraryServiceProvider)
          .updateBookCover(_book, result.first.path!);
      if (!mounted) return;
      setState(() {}); // Refresh UI
    }
  }

  @override
  Widget build(BuildContext context) {
    final book = _book;
    final theme = FluentTheme.of(context);

    return ContentDialog(
      title: Text(
        book.title ?? 'Unknown',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      constraints: const BoxConstraints(maxWidth: 640),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  children: [
                    Container(
                      width: 150,
                      height: 220,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        color: theme.resources.cardBackgroundFillColorDefault,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.2),
                            blurRadius: 8,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: book.coverPath != null
                            ? Image.file(
                                File(book.coverPath!),
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) =>
                                    const Icon(
                                      FluentIcons.music_note,
                                      size: 64,
                                    ),
                              )
                            : const Icon(FluentIcons.music_note, size: 64),
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: 150,
                      child: FilledButton(
                        onPressed: _pickNewCover,
                        child: const Text(
                          'Change Cover',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    if (book.path != null) ...[
                      const SizedBox(height: 8),
                      SizedBox(
                        width: 150,
                        child: Button(
                          onPressed: _isReloadingMetadata
                              ? null
                              : _reloadMetadataFromFile,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (_isReloadingMetadata)
                                const SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: ProgressRing(strokeWidth: 2),
                                )
                              else
                                const Icon(FluentIcons.refresh, size: 12),
                              const SizedBox(width: 6),
                              const Flexible(
                                child: Text(
                                  'Reload Metadata',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                  ],
                ),
                const SizedBox(width: 24),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _InfoRow(
                        label: 'Author',
                        value: book.author ?? 'Unknown',
                        onTap: (book.author != null && book.author!.isNotEmpty)
                            ? () {
                                ref
                                    .read(librarySearchQueryProvider.notifier)
                                    .setQuery(book.author!);
                                Navigator.pop(context);
                              }
                            : null,
                      ),
                      _InfoRow(
                        label: 'Narrator',
                        value: book.narrator ?? 'Unknown',
                      ),
                      _InfoRow(label: 'Album', value: book.album ?? 'N/A'),
                      _InfoRow(
                        label: 'Series',
                        value: book.series != null
                            ? '${book.series}${book.seriesIndex != null ? ' #${book.seriesIndex}' : ''}'
                            : 'N/A',
                        onTap: (book.series != null && book.series!.isNotEmpty)
                            ? () {
                                ref
                                    .read(librarySearchQueryProvider.notifier)
                                    .setQuery(book.series!);
                                Navigator.pop(context);
                              }
                            : null,
                      ),
                      _InfoRow(
                        label: 'Length',
                        value: _formatDuration(book.durationSeconds),
                      ),
                      _InfoRow(
                        label: 'Location',
                        value: book.path ?? 'Unknown',
                        isPath: true,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (book.description != null && book.description!.isNotEmpty) ...[
              const SizedBox(height: 24),
              Text('Description', style: theme.typography.subtitle),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.resources.cardBackgroundFillColorDefault,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: theme.resources.dividerStrokeColorDefault,
                  ),
                ),
                child: Text(book.description!, style: theme.typography.body),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (book.path != null)
          FilledButton(
            onPressed: () {
              ref.read(playbackSyncProvider).resumeBook(book.path!);
              Navigator.pop(context);
            },
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(FluentIcons.play, size: 12),
                SizedBox(width: 6),
                Text('Play'),
              ],
            ),
          ),
        Button(
          onPressed: () {
            Navigator.pop(context);
            showDialog(
              context: context,
              builder: (context) => MetadataEditor(book: book),
            );
          },
          child: const Text(
            'Edit Metadata',
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Button(
          child: const Text('Close'),
          onPressed: () => Navigator.pop(context),
        ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.isPath = false,
    this.onTap,
  });
  final String label;
  final String value;
  final bool isPath;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = FluentTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.typography.caption?.copyWith(
              color: theme.typography.caption?.color?.withValues(alpha: 0.6),
            ),
          ),
          const SizedBox(height: 2),
          if (onTap != null)
            HyperlinkButton(
              onPressed: onTap,
              style: ButtonStyle(
                padding: WidgetStateProperty.all(EdgeInsets.zero),
              ),
              child: Text(
                value,
                style: theme.typography.bodyStrong?.copyWith(
                  color: theme.accentColor,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            )
          else
            Text(
              value,
              style: theme.typography.bodyStrong,
              maxLines: isPath ? 2 : 1,
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
    );
  }
}
