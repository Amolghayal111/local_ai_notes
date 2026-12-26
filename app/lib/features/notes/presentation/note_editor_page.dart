import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/logging/app_logger.dart';
import '../../../core/providers/app_providers.dart';
import '../../../data/providers/notes_providers.dart';
import '../../../data/repositories/drift_notes_repository.dart';

/// Note editor with local autosave, tags, and no cloud dependency.
///
/// Opening with a `noteId` loads that note; opening without one creates a new
/// note the first time there is something to save.
class NoteEditorPage extends ConsumerStatefulWidget {
  const NoteEditorPage({super.key, this.noteId});

  final String? noteId;

  @override
  ConsumerState<NoteEditorPage> createState() => _NoteEditorPageState();
}

class _NoteEditorPageState extends ConsumerState<NoteEditorPage> {
  static const Duration _autosaveDelay = Duration(milliseconds: 600);

  late final TextEditingController _titleController;
  late final TextEditingController _bodyController;
  late final TextEditingController _tagsController;
  late final AppLogger _logger;
  late final Future<DriftNotesRepository> _repositoryFuture;

  String? _currentId;
  bool _loading = false;
  bool _loaded = false;
  bool _dirty = false;
  bool _saving = false;
  bool _pendingFlush = false;
  bool _suppressChanges = false;
  String? _loadError;
  String _saveStatus = 'Draft not saved yet';
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _currentId = widget.noteId;
    _logger = ref.read(appLoggerProvider);
    _repositoryFuture = ref.read(notesRepositoryProvider.future);
    _titleController = TextEditingController()..addListener(_onEdited);
    _bodyController = TextEditingController()..addListener(_onEdited);
    _tagsController = TextEditingController()..addListener(_onEdited);
    if (_currentId != null) {
      _loading = true;
      unawaited(_loadExisting(_currentId!));
    } else {
      _loaded = true;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _titleController.dispose();
    _bodyController.dispose();
    _tagsController.dispose();
    super.dispose();
  }

  Future<void> _loadExisting(String id) async {
    try {
      final repository = await _repositoryFuture;
      final note = await repository.getNote(id);
      if (note == null) {
        if (mounted) {
          setState(() {
            _loading = false;
            _loadError =
                'This note could not be found. It may have been '
                'deleted from this device.';
          });
        }
        return;
      }
      final tags = await repository.getTagsForNote(id);
      if (!mounted) {
        return;
      }
      _suppressChanges = true;
      _titleController.text = note.title;
      _bodyController.text = note.body;
      _tagsController.text = tags.map((tag) => tag.name).join(', ');
      _suppressChanges = false;
      setState(() {
        _loading = false;
        _loaded = true;
        _dirty = false;
        _saveStatus = 'Saved';
      });
    } catch (error, stackTrace) {
      _logger.error('note.load_failed', error, stackTrace);
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError =
              'This note could not be opened. Your notes are still '
              'on this device.';
        });
      }
    }
  }

  List<String> _parsedTags() {
    return DriftNotesRepository.normalizeTagNames(
      _tagsController.text.split(','),
    );
  }

  bool _hasContent() {
    return _titleController.text.trim().isNotEmpty ||
        _bodyController.text.trim().isNotEmpty ||
        _parsedTags().isNotEmpty;
  }

  void _onEdited() {
    if (_suppressChanges || !_loaded) {
      return;
    }
    _debounce?.cancel();
    final canPersist = _currentId != null || _hasContent();
    if (mounted) {
      setState(() {
        _dirty = canPersist;
        _saveStatus = canPersist ? 'Unsaved changes' : 'Draft not saved yet';
      });
    }
    if (!canPersist) {
      return;
    }
    _debounce = Timer(_autosaveDelay, () {
      unawaited(_flush());
    });
  }

  /// Persists the current editor text. Safe to call at any time.
  Future<void> _flush() async {
    _debounce?.cancel();
    if (!_loaded || _loadError != null) {
      return;
    }
    final id = _currentId;
    final title = _titleController.text;
    final body = _bodyController.text;
    final tags = _parsedTags();
    if (id == null && !_hasContent()) {
      if (mounted) {
        setState(() {
          _dirty = false;
          _saveStatus = 'Draft not saved yet';
        });
      }
      return;
    }
    if (id != null && !_dirty) {
      return;
    }
    if (_saving) {
      _pendingFlush = true;
      return;
    }
    _saving = true;
    if (mounted) {
      setState(() => _saveStatus = 'Saving…');
    }
    final messenger = mounted ? ScaffoldMessenger.of(context) : null;
    var saved = false;
    try {
      final repository = await _repositoryFuture;
      if (id == null) {
        final created = await repository.createNote(
          title: title,
          body: body,
          tags: tags,
        );
        _currentId = created.id;
      } else {
        await repository.updateNote(id, title: title, body: body, tags: tags);
      }
      saved = true;
    } catch (error, stackTrace) {
      _logger.error('note.save_failed', error, stackTrace);
      messenger?.showSnackBar(
        const SnackBar(
          content: Text("Couldn't save this note. Your text is still here."),
        ),
      );
    } finally {
      _saving = false;
      if (saved && mounted) {
        final stillDirty =
            _titleController.text != title ||
            _bodyController.text != body ||
            !_sameTags(_parsedTags(), tags);
        _dirty = stillDirty;
        setState(() => _saveStatus = stillDirty ? 'Unsaved changes' : 'Saved');
        if (stillDirty) {
          _debounce = Timer(_autosaveDelay, () {
            unawaited(_flush());
          });
        }
      } else if (!saved) {
        if (mounted) {
          setState(() => _saveStatus = 'Not saved');
        }
      }
      if (_pendingFlush) {
        _pendingFlush = false;
        if (_dirty) {
          unawaited(_flush());
        }
      }
    }
  }

  static bool _sameTags(List<String> a, List<String> b) {
    if (a.length != b.length) {
      return false;
    }
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) {
        return false;
      }
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isNew = widget.noteId == null;

    return PopScope(
      onPopInvokedWithResult: (didPop, result) {
        if (didPop && (_dirty || _saving)) {
          unawaited(_flush());
        }
      },
      child: Scaffold(
        appBar: AppBar(
          toolbarHeight: 64,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(isNew ? 'New note' : 'Edit note'),
              Text(
                _saveStatus,
                key: const ValueKey('editor_save_status'),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: FilledButton(
                  key: const ValueKey('editor_save_button'),
                  onPressed: (_loading || _loaded == false || _saving)
                      ? null
                      : () => unawaited(_flush()),
                  child: const Text('Save'),
                ),
              ),
            ),
          ],
        ),
        body: SafeArea(top: false, child: _buildBody(theme, scheme)),
      ),
    );
  }

  Widget _buildBody(ThemeData theme, ColorScheme scheme) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, size: 44, color: scheme.error),
              const SizedBox(height: 12),
              Text(
                _loadError!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
              ),
              const SizedBox(height: 16),
              FilledButton.tonal(
                key: const ValueKey('editor_go_back_button'),
                onPressed: () => Navigator.of(context).maybePop(),
                child: const Text('Go back'),
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      children: [
        Container(
          key: const ValueKey('editor_autosave_notice'),
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: scheme.secondaryContainer,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Icon(
                Icons.lock_outline,
                size: 20,
                color: scheme.onSecondaryContainer,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Autosave is on. This note stays on this device.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSecondaryContainer,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              TextField(
                key: const ValueKey('note_title_field'),
                controller: _titleController,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.next,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
                decoration: const InputDecoration(
                  hintText: 'Title',
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              const SizedBox(height: 8),
              Divider(color: scheme.outlineVariant),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('note_body_field'),
                controller: _bodyController,
                keyboardType: TextInputType.multiline,
                textCapitalization: TextCapitalization.sentences,
                minLines: 10,
                maxLines: null,
                style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
                decoration: const InputDecoration(
                  hintText: 'Start writing…',
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              const SizedBox(height: 20),
              Divider(color: scheme.outlineVariant),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('note_tags_field'),
                controller: _tagsController,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  labelText: 'Tags',
                  hintText: 'Add tags separated by commas',
                  prefixIcon: Icon(Icons.sell_outlined),
                  helperText: 'Tags are saved in lowercase so you can filter.',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
