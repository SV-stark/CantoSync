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
  bool _isReloadingFromFile = false;
  String? _pendingCoverPath;

  Future<void> _pickLocalCover() async {
    final files = await FilePicker.pickFiles(type: FileType.image);
    if (files.isEmpty || files.first.path == null) return;
    if (!mounted) return;
    setState(() => _pendingCoverPath = files.first.path!);
  }

  Future<void> _reloadFromFile() async {
    final path = widget.book.path;
    if (path == null || _isReloadingFromFile) return;

    setState(() => _isReloadingFromFile = true);
    try {
      final refreshed = await ref
          .read(libraryServiceProvider)
          .reloadBookMetadata(path);
      if (!mounted || refreshed == null) return;

      setState(() {
        _titleController.text = refreshed.title ?? '';
        _authorController.text = refreshed.author ?? '';
        _albumController.text = refreshed.album ?? '';
        _narratorController.text = refreshed.narrator ?? '';
        _descriptionController.text = refreshed.description ?? '';
        _pendingCoverPath = refreshed.coverPath;
      });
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
        setState(() => _isReloadingFromFile = false);
      }
    }
  }

  Future<void> _searchOnline() async {
    final initialQuery = [
      _titleController.text.trim(),
      _authorController.text.trim(),
    ].where((s) => s.isNotEmpty).join(' ');

    final selected = await showDialog<OnlineBookResult>(
      context: context,
      builder: (dialogContext) => _OnlineMetadataSearchDialog(
        initialQuery: initialQuery,
        service: ref.read(onlineMetadataServiceProvider),
      ),
    );
    if (selected == null || !mounted) return;

    setState(() {
      _titleController.text = selected.title;
      if (selected.author != null && selected.author!.isNotEmpty) {
        _authorController.text = selected.author!;
      }
      if (selected.narrator != null && selected.narrator!.isNotEmpty) {
        _narratorController.text = selected.narrator!;
      }
      if (selected.series != null && selected.series!.isNotEmpty) {
        _seriesController.text = selected.series!;
      }
      if (selected.seriesIndex != null) {
        _seriesIndexController.text = selected.seriesIndex.toString();
      }
      if (selected.description != null && selected.description!.isNotEmpty) {
        _descriptionController.text = selected.description!;
      }
    });

    if (selected.coverUrl != null) {
      final downloaded = await ref
          .read(onlineMetadataServiceProvider)
          .downloadCoverToCache(selected.coverUrl!);
      if (downloaded != null && mounted) {
        setState(() => _pendingCoverPath = downloaded);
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
      constraints: const BoxConstraints(maxWidth: 640),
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
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (widget.book.path != null)
                  Button(
                    onPressed: _isReloadingFromFile ? null : _reloadFromFile,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_isReloadingFromFile)
                          const SizedBox(
                            width: 12,
                            height: 12,
                            child: ProgressRing(strokeWidth: 2),
                          )
                        else
                          const Icon(FluentIcons.refresh, size: 12),
                        const SizedBox(width: 6),
                        const Text('Reload Metadata from File'),
                      ],
                    ),
                  ),
                Button(
                  onPressed: _searchOnline,
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(FluentIcons.globe, size: 12),
                      SizedBox(width: 6),
                      Text('Search Online'),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        Button(
          child: const Text('Cancel'),
          onPressed: () => Navigator.pop(context),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}

class _OnlineMetadataSearchDialog extends StatefulWidget {
  const _OnlineMetadataSearchDialog({
    required this.initialQuery,
    required this.service,
  });

  final String initialQuery;
  final OnlineMetadataService service;

  @override
  State<_OnlineMetadataSearchDialog> createState() =>
      _OnlineMetadataSearchDialogState();
}

class _OnlineMetadataSearchDialogState
    extends State<_OnlineMetadataSearchDialog> {
  late final TextEditingController _queryController;
  MetadataSource _source = MetadataSource.audible;
  AudibleRegion _region = AudibleRegion.us;
  bool _isLoading = false;
  String? _errorMessage;
  List<OnlineBookResult> _results = const [];

  @override
  void initState() {
    super.initState();
    _queryController = TextEditingController(text: widget.initialQuery);
    if (widget.initialQuery.trim().isNotEmpty) {
      _runSearch();
    }
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  Future<void> _runSearch() async {
    final query = _queryController.text.trim();
    if (query.isEmpty || _isLoading) return;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    final outcome = await widget.service.searchBooksWithStatus(
      query,
      source: _source,
      region: _region,
    );
    if (!mounted) return;
    setState(() {
      _isLoading = false;
      _results = outcome.results;
      _errorMessage = outcome.errorMessage;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ContentDialog(
      title: const Text('Online Metadata Search'),
      constraints: const BoxConstraints(maxWidth: 600),
      content: SizedBox(
        height: 400,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextBox(
                    controller: _queryController,
                    placeholder: 'Title, author, or series...',
                    onSubmitted: (_) => _runSearch(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _isLoading ? null : _runSearch,
                  child: const Text('Search'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Source:'),
                    const SizedBox(width: 8),
                    ComboBox<MetadataSource>(
                      value: _source,
                      items: MetadataSource.values
                          .map(
                            (s) => ComboBoxItem(value: s, child: Text(s.label)),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value == null || value == _source) return;
                        setState(() => _source = value);
                        _runSearch();
                      },
                    ),
                  ],
                ),
                if (_source != MetadataSource.openLibrary)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Region:'),
                      const SizedBox(width: 8),
                      ComboBox<AudibleRegion>(
                        value: _region,
                        items: AudibleRegion.values
                            .map(
                              (r) =>
                                  ComboBoxItem(value: r, child: Text(r.label)),
                            )
                            .toList(),
                        onChanged: (value) {
                          if (value == null || value == _region) return;
                          setState(() => _region = value);
                          _runSearch();
                        },
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (_errorMessage != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InfoBar(
                  title: const Text('Search Error'),
                  content: Text(_errorMessage!),
                  severity: InfoBarSeverity.warning,
                ),
              ),
            Expanded(
              child: _isLoading
                  ? const Center(child: ProgressRing())
                  : _results.isEmpty
                  ? const Center(child: Text('No matching books found.'))
                  : ListView.builder(
                      itemCount: _results.length,
                      itemBuilder: (context, index) {
                        final r = _results[index];
                        final year = r.firstPublishYear != null
                            ? ' (${r.firstPublishYear})'
                            : '';
                        final subtitleParts = <String>[
                          r.author ?? 'Unknown Author',
                          if (r.narrator != null && r.narrator!.isNotEmpty)
                            'Narrated by ${r.narrator}',
                          if (r.series != null && r.series!.isNotEmpty)
                            '${r.series}${r.seriesIndex != null ? ' #${r.seriesIndex}' : ''}',
                        ];
                        return ListTile(
                          title: Text(
                            '${r.title}$year',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            subtitleParts.join(' • '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: r.coverUrl != null
                              ? const Icon(FluentIcons.photo2, size: 16)
                              : null,
                          onPressed: () => Navigator.pop(context, r),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        Button(
          child: const Text('Close'),
          onPressed: () => Navigator.pop(context),
        ),
      ],
    );
  }
}
