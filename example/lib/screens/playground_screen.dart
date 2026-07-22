import 'dart:convert';

import 'package:coflui/coflui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../samples/playground_templates.dart';
import '../widgets/json_tree_editor.dart';

/// A live JSON → UI playground.
///
/// Edit JSON on the left (or top on mobile), tap **Render**, and the result
/// appears instantly on the right (or below). Invalid JSON shows a friendly
/// error instead of crashing. Load a preset from the template chooser to get
/// started fast.
///
/// The JSON editor has a built-in **find** bar (toggle with the 🔍 icon or
/// Ctrl/Cmd+F) that highlights matches and navigates between them.
///
/// This screen demonstrates the core promise of Coflui's dynamic engine:
/// the *entire* UI on the right is built from the JSON string on the left —
/// no hand-written widgets.
class PlaygroundScreen extends StatefulWidget {
  const PlaygroundScreen({super.key});

  @override
  State<PlaygroundScreen> createState() => _PlaygroundScreenState();
}

class _PlaygroundScreenState extends State<PlaygroundScreen> {
  late final JsonTreeEditorController _treeCtrl;
  late final TextEditingController _searchCtrl;
  late final FocusNode _searchFocus;
  late final _PlaygroundController _uiController;

  /// Components currently rendered in the preview pane.
  List<UIComponent> _components = const [];

  /// Last parse error, or null when JSON is valid.
  String? _error;

  // ── Find bar state ────────────────────────────────────────────────────
  bool _searchOpen = false;
  String _query = '';
  bool _caseSensitive = false;

  @override
  void initState() {
    super.initState();
    DynamicUIBootstrap.registerDefaults();
    _uiController = _PlaygroundController();
    _treeCtrl = JsonTreeEditorController();
    _treeCtrl.loadFromString(playgroundTemplates.first.json);
    _searchCtrl = TextEditingController();
    _searchFocus = FocusNode(onKeyEvent: _onSearchKeyEvent);
    _render(); // render the default template immediately.
  }

  @override
  void dispose() {
    _treeCtrl.dispose();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    _uiController.dispose();
    super.dispose();
  }

  // ── JSON render / beautify ────────────────────────────────────────────

  void _render() {
    try {
      final source = _treeCtrl.toJsonString();
      final parsed = jsonDecode(source);
      final components = UIComponent.fromJsonList(parsed);
      setState(() {
        _components = components;
        _error = null;
      });
      _uiController.loadFromJson(parsed);
    } on FormatException catch (e) {
      setState(() => _error = 'JSON tidak valid: ${e.message}');
    } catch (e) {
      setState(() => _error = 'Gagal parse: $e');
    }
  }

  void _loadTemplate(PlaygroundTemplate t) {
    _treeCtrl.loadFromString(t.json);
    _render();
  }

  void _formatJson() {
    try {
      final formatted = _treeCtrl.toJsonString();
      _treeCtrl.loadFromString(formatted);
      setState(() => _error = null);
    } catch (e) {
      setState(() => _error = 'Tidak bisa format: $e');
    }
  }

  void _toggleSearch() {
    setState(() {
      _searchOpen = !_searchOpen;
      if (_searchOpen) {
        _searchFocus.requestFocus();
      } else {
        _searchCtrl.clear();
        _query = '';
        _treeCtrl.search('');
      }
    });
  }

  void _onSearchChanged(String q) {
    _query = q;
    _treeCtrl.search(q, caseSensitive: _caseSensitive);
    setState(() {});
  }

  /// Key handler attached to the find box's [FocusNode].
  ///   Enter       → next match
  ///   Shift+Enter → previous match
  KeyEventResult _onSearchKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey != LogicalKeyboardKey.enter) {
      return KeyEventResult.ignored;
    }
    final kb = HardwareKeyboard.instance;
    if (kb.isControlPressed || kb.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    if (kb.isShiftPressed) {
      _prevMatch();
    } else {
      _nextMatch();
    }
    return KeyEventResult.handled;
  }

  void _nextMatch() {
    _treeCtrl.nextMatch();
    setState(() {});
  }

  void _prevMatch() {
    _treeCtrl.prevMatch();
    setState(() {});
  }

  String get _matchLabel {
    if (_query.isEmpty) return '';
    final total = _treeCtrl.totalMatches;
    if (total == 0) return '0/0';
    return '${_treeCtrl.searchIndex + 1}/$total';
  }

  @override
  Widget build(BuildContext context) {
    final wide = !CofluiBreakpoints.isMobile(context);

    return Shortcuts(
      shortcuts: _shortcuts,
      child: Actions(
        actions: <Type, Action<Intent>>{
          _FindIntent: CallbackAction<_FindIntent>(
            onInvoke: (_) => _toggleSearch(),
          ),
          _CloseSearchIntent: CallbackAction<_CloseSearchIntent>(
            onInvoke: (_) {
              if (_searchOpen) _toggleSearch();
              return null;
            },
          ),
          _RenderIntent: CallbackAction<_RenderIntent>(
            onInvoke: (_) => _render(),
          ),
        },
        child: Focus(
          autofocus: true,
          child: _scaffold(context, wide),
        ),
      ),
    );
  }

  Widget _scaffold(BuildContext context, bool wide) => Scaffold(
        appBar: AppBar(
          title: const Text('Playground — JSON → UI'),
          actions: [
            IconButton(
              tooltip: 'Format JSON',
              icon: const Icon(Icons.format_align_left),
              onPressed: _formatJson,
            ),
            PopupMenuButton<PlaygroundTemplate>(
              tooltip: 'Muat template',
              icon: const Icon(Icons.collections_bookmark_outlined),
              onSelected: _loadTemplate,
              itemBuilder: (_) => [
                for (final t in playgroundTemplates)
                  PopupMenuItem(
                    value: t,
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(t.name),
                      subtitle: Text(
                        t.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
        body: wide ? _split(context) : _stacked(context),
      );

  // ── Layouts ─────────────────────────────────────────────────────────

  Widget _split(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(flex: 1, child: _editorPane(context)),
          const VerticalDivider(width: 1),
          Expanded(flex: 1, child: _previewPane(context)),
        ],
      );

  Widget _stacked(BuildContext context) => Column(
        children: [
          SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.42,
            child: _editorPane(context),
          ),
          const Divider(height: 1),
          Expanded(child: _previewPane(context)),
        ],
      );

  // ── Editor pane (with find bar) ──────────────────────────────────────

  Widget _editorPane(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header: label + find toggle.
            Row(
              children: [
                const _PaneLabel('JSON Tree'),
                const Spacer(),
                IconButton(
                  tooltip: 'Cari (Ctrl/Cmd+F)',
                  visualDensity: VisualDensity.compact,
                  iconSize: 18,
                  isSelected: _searchOpen,
                  selectedIcon: const Icon(Icons.search_off),
                  icon: const Icon(Icons.search),
                  onPressed: _toggleSearch,
                ),
              ],
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 150),
              child: _searchOpen
                  ? Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: _findBar(),
                    )
                  : const SizedBox.shrink(),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  decoration: BoxDecoration(
                    color: CofluiColors.surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: CofluiColors.inputBorder),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: JsonTreeEditorWidget(controller: _treeCtrl),
                  ),
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: CofluiColors.error.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                      color: CofluiColors.error.withValues(alpha: 0.3)),
                ),
                child: Text(
                  _error!,
                  style: TextStyle(
                    color: CofluiColors.error,
                    fontSize: 12,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
            CofluiButton(
              label: 'Render ▶',
              icon: Icons.play_arrow,
              variant: CofluiButtonVariant.primary,
              fullWidth: true,
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              onPressed: _render,
            ),
          ],
        ),
      );

  Widget _findBar() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: CofluiColors.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: CofluiColors.inputBorder),
        ),
        child: Row(
          children: [
            Icon(Icons.search,
                size: 16, color: CofluiColors.onSurfaceVariant),
            const SizedBox(width: 6),
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                focusNode: _searchFocus,
                style: const TextStyle(fontSize: 13),
                decoration: const InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: 'Cari...',
                  contentPadding: EdgeInsets.symmetric(vertical: 10),
                ),
                onChanged: _onSearchChanged,
              ),
            ),
            SizedBox(
              width: 40,
              child: Text(
                _matchLabel,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: _treeCtrl.totalMatches == 0
                      ? CofluiColors.disabled
                      : CofluiColors.onSurfaceVariant,
                ),
              ),
            ),
            _iconBtn(
              tooltip: 'Case sensitive',
              icon: Icons.text_fields,
              toggled: _caseSensitive,
              onTap: () {
                setState(() {
                  _caseSensitive = !_caseSensitive;
                  _treeCtrl.search(_query, caseSensitive: _caseSensitive);
                });
              },
            ),
            _iconBtn(
              tooltip: 'Sebelumnya (↑)',
              icon: Icons.keyboard_arrow_up,
              enabled: _treeCtrl.totalMatches > 0,
              onTap: _prevMatch,
            ),
            _iconBtn(
              tooltip: 'Berikutnya (↓)',
              icon: Icons.keyboard_arrow_down,
              enabled: _treeCtrl.totalMatches > 0,
              onTap: _nextMatch,
            ),
            _iconBtn(
              tooltip: 'Tutup (Esc)',
              icon: Icons.close,
              onTap: _toggleSearch,
            ),
          ],
        ),
      );

  Widget _iconBtn({
    required String tooltip,
    required IconData icon,
    bool toggled = false,
    bool enabled = true,
    required VoidCallback onTap,
  }) => IconButton(
    tooltip: tooltip,
    iconSize: 18,
    visualDensity: VisualDensity.compact,
    color: toggled
        ? CofluiColors.primary
        : (enabled ? CofluiColors.onSurfaceVariant : CofluiColors.disabled),
    icon: Icon(icon),
    onPressed: enabled ? onTap : null,
  );

  // ── Preview pane ────────────────────────────────────────────────────

  Widget _previewPane(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const _PaneLabel('Preview'),
                const Spacer(),
                ValueListenableBuilder<String>(
                  valueListenable: _uiController._actionLog,
                  builder: (_, log, __) => Text(
                    log,
                    style: TextStyle(
                      fontSize: 11,
                      color: CofluiColors.onSurfaceVariant,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: _components.isEmpty
                    ? _empty(context)
                    : ListView(
                        key: ValueKey(_components.length),
                        padding: const EdgeInsets.only(bottom: 12),
                        children: [
                          for (final c in _components)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: DynamicUIWidget(c, controller: _uiController),
                            ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      );

  // ── Editor field + line-number gutter ───────────────────────────────
  // Removed: replaced by JsonTreeEditorWidget above.

  Widget _empty(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.auto_awesome_outlined,
                size: 40, color: CofluiColors.onSurfaceVariant),
            const SizedBox(height: 8),
            Text(
              'Komponen yang valid akan tampil di sini',
              style: TextStyle(color: CofluiColors.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
}

/// Shortcuts handled at the playground level: Ctrl/Cmd+F to open find,
/// Escape to close it, and Ctrl/Cmd+Enter to render the JSON.
const _shortcuts = <ShortcutActivator, Intent>{
  SingleActivator(LogicalKeyboardKey.keyF, control: true): _FindIntent(),
  SingleActivator(LogicalKeyboardKey.keyF, meta: true): _FindIntent(),
  SingleActivator(LogicalKeyboardKey.enter, control: true): _RenderIntent(),
  SingleActivator(LogicalKeyboardKey.enter, meta: true): _RenderIntent(),
  SingleActivator(LogicalKeyboardKey.escape): _CloseSearchIntent(),
};

class _FindIntent extends Intent {
  const _FindIntent();
}

class _CloseSearchIntent extends Intent {
  const _CloseSearchIntent();
}

class _RenderIntent extends Intent {
  const _RenderIntent();
}

/// Tiny label with an accent dot for each pane header.
class _PaneLabel extends StatelessWidget {
  final String text;
  const _PaneLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            color: CofluiColors.primary,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 6),
        Text(
          text.toUpperCase(),
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
            color: CofluiColors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// Controller for the playground preview. Logs button actions so the user
/// can see them fire (proves the dynamic widgets are interactive).
class _PlaygroundController extends CofluiFormController {
  final ValueNotifier<String> _actionLog = ValueNotifier('Siap.');

  @override
  void onAction(String action, String componentId) {
    _actionLog.value = 'action: "$action" • id: "$componentId"';
  }
}
