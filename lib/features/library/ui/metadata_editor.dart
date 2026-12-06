import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:fluent_ui/fluent_ui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:canto_sync/core/services/online_metadata_service.dart';
import 'package:canto_sync/features/library/data/book.dart';
import 'package:canto_sync/features/library/data/library_service.dart';

class MetadataEditor extends ConsumerStatefulWidget {
  const MetadataEditor({super.key, required this.book});
  final Book book;

  @override
  ConsumerState<MetadataEditor> createState() => _MetadataEditorState();
}

class _MetadataEditorState extends ConsumerState<MetadataEditor> {
  late TextEditingController _titleController;
  late TextEditingController _authorController;
  late TextEditingController _albumController;
  late TextEditingController _seriesController;
  late TextEditingController _seriesIndexController;
  late TextEditingController _narratorController;
  late TextEditingController _descriptionController;

  String? _titleError;
  String? _seriesIndexError;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.book.title);
    _authorController = TextEditingController(text: widget.book.author);
    _albumController = TextEditingController(text: widget.book.album);
    _seriesController = TextEditingController(text: widget.book.series);
    _seriesIndexController = TextEditingController(
      text: widget.book.seriesIndex?.toString() ?? '',
    );
    _narratorController = TextEditingController(text: widget.book.narrator);
    _descriptionController = TextEditingController(
      text: widget.book.description,
    );
  }

  @override
  void dispose() {
    _titleController.dispose();
    _authorController.dispose();
    _albumController.dispose();
    _seriesController.dispose();
    _seriesIndexController.dispose();
    _narratorController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  bool _isSaving = false;
  bool _isSearchingOnline = false;
  String? _pendingCoverPath;

  Future<void> _pickLocalCover() async {
    final files = await FilePicker.pickFiles(type: FileType.image);
    if (files.isEmpty || files.first.path == null) return;
    if (!mounted) return;
    setState(() => _pendingCoverPath = files.first.path!);
  }

  Future<void> _searchOnline() async {
    if (_isSearchingOnline) return;
    final query = [
      _titleController.text.trim(),
      _authorController.text.trim(),
    ].where((s) => s.isNotEmpty).join(' ');
    if (query.isEmpty) return;

    setState(() => _isSearchingOnline = true);
    try {
      final results = await ref
          .read(onlineMetadataServiceProvider)
          .searchBooks(query);
      if (!mounted) return;

      await showDialog<void>(
        context: context,
        builder: (dialogContext) => ContentDialog(
          title: const Text('Online Metadata Results'),
          content: SizedBox(
            width: 420,
            height: 320,
            child: results.isEmpty
                ? const Center(child: Text('No matching books found.'))
                : ListView.builder(
                    itemCount: results.length,
                    itemBuilder: (context, index) {
                      final r = results[index];
                      final year = r.firstPublishYear != null
                          ? ' (${r.firstPublishYear})'
                          : '';
                      return ListTile(
                        title: Text('${r.title}$year'),
                        subtitle: Text(r.author ?? 'Unknown Author'),
                        trailing: r.coverUrl != null
                            ? const Icon(FluentIcons.photo2, size: 16)
                            : null,
                        onPressed: () async {
                          _titleController.text = r.title;
                          if (r.author != null && r.author!.isNotEmpty) {
                            _authorController.text = r.author!;
                          }
                          if (r.coverUrl != null) {
                            final downloaded = await ref
                                .read(onlineMetadataServiceProvider)
                                .downloadCoverToCache(r.coverUrl!);
                            if (downloaded != null && mounted) {
                              setState(() => _pendingCoverPath = downloaded);
                            }
                          }
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                        },
                      );
                    },
                  ),
          ),
          actions: [
            Button(
              child: const Text('Close'),
              onPressed: () => Navigator.pop(dialogContext),
            ),
          ],
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isSearchingOnline = false);
      }
    }
  }

  Future<void> _save() async {
    if (_isSaving) return;
    setState(() {
      _titleError = null;
      _seriesIndexError = null;
    });

    final titleText = _titleController.text.trim();
    final seriesIndexText = _seriesIndexController.text.trim();
    bool hasError = false;

    if (titleText.isEmpty) {
      setState(() {
        _titleError = 'Title is required';
      });
      hasError = true;
    }

    if (seriesIndexText.isNotEmpty) {
      final index = int.tryParse(seriesIndexText);
      if (index == null || index < 1) {
        setState(() {
          _seriesIndexError = 'Must be positive';
        });
        hasError = true;
      }
    }

    if (hasError) return;

    _isSaving = true;
    try {
      final libraryService = ref.read(libraryServiceProvider);
      final bookPath = widget.book.path;
      final bookToSave =
          (bookPath != null
              ? await libraryService.getBookByPath(bookPath)
              : null) ??
          widget.book;

      bookToSave.title = titleText;
      bookToSave.author = _authorController.text;
      bookToSave.album = _albumController.text;
      bookToSave.series = _seriesController.text.isNotEmpty
          ? _seriesController.text
          : null;
      bookToSave.narrator = _narratorController.text;
      bookToSave.description = _descriptionController.text;

      // Parse series index if provided
      if (seriesIndexText.isNotEmpty) {
        final index = int.tryParse(seriesIndexText);
        bookToSave.seriesIndex = index;
      } else {
        bookToSave.seriesIndex = null;
      }

      if (_pendingCoverPath != null) {
        bookToSave.coverPath = _pendingCoverPath;
      }

      await libraryService.saveBook(bookToSave);
      if (mounted) Navigator.pop(context);
    } finally {
      _isSaving = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ContentDialog(
      title: const Text('Edit Metadata'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  children: [
                    Container(
                      width: 100,
                      height: 100,
                      margin: const EdgeInsets.only(right: 16),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        color: FluentTheme.of(
                          context,
                        ).resources.subtleFillColorSecondary,
                        image:
                            (_pendingCoverPath ?? widget.book.coverPath) != null
                            ? DecorationImage(
                                image: FileImage(
                                  File(
                                    _pendingCoverPath ?? widget.book.coverPath!,
                                  ),
                                ),
                                fit: BoxFit.cover,
                                onError: (exception, stackTrace) {},
                              )
                            : null,
                      ),
                      child:
                          (_pendingCoverPath ?? widget.book.coverPath) == null
                          ? const Icon(FluentIcons.music_note, size: 32)
                          : null,
                    ),
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.only(right: 16),
                      child: Button(
                        onPressed: _pickLocalCover,
                        child: const Text('Change Cover'),
                      ),
                    ),
                  ],
                ),
                Expanded(
                  child: Column(
                    children: [
                      InfoLabel(
                        label: 'Title',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            TextBox(
                              controller: _titleController,
                              placeholder: 'Title',
                            ),
                            if (_titleError != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 4.0),
                                child: Text(
                                  _titleError!,
                                  style: TextStyle(color: Colors.red),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      InfoLabel(
                        label: 'Author',
                        child: TextBox(
                          controller: _authorController,
                          placeholder: 'Author',
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            InfoLabel(
              label: 'Album',
              child: TextBox(
                controller: _albumController,
                placeholder: 'Album',
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: InfoLabel(
                    label: 'Series',
                    child: TextBox(
                      controller: _seriesController,
                      placeholder: 'Series',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 1,
                  child: InfoLabel(
                    label: 'Book #',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextBox(
                          controller: _seriesIndexController,
                          placeholder: '#',
                          keyboardType: TextInputType.number,
                        ),
                        if (_seriesIndexError != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 4.0),
                            child: Text(
                              _seriesIndexError!,
                              style: TextStyle(color: Colors.red, fontSize: 11),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            InfoLabel(
              label: 'Narrator',
              child: TextBox(
                controller: _narratorController,
                placeholder: 'Narrator',
              ),
            ),
            const SizedBox(height: 12),
            InfoLabel(
              label: 'Description / Synopsis',
              child: TextBox(
                controller: _descriptionController,
                placeholder: 'Enter synopsis...',
                maxLines: 5,
                minLines: 3,
              ),
            ),
          ],
        ),
      ),
      actions: [
        Button(
          onPressed: _isSearchingOnline ? null : _searchOnline,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_isSearchingOnline)
                const SizedBox(
                  width: 12,
                  height: 12,
                  child: ProgressRing(strokeWidth: 2),
                )
              else
                const Icon(FluentIcons.globe, size: 12),
              const SizedBox(width: 6),
              const Text('Search Online'),
            ],
          ),
        ),
        Button(
          child: const Text('Cancel'),
          onPressed: () => Navigator.pop(context),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
