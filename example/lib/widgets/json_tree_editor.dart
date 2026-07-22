import 'dart:convert';
import 'package:flutter/material.dart';

// ── Internal helpers ─────────────────────────────────────────────

enum _JsonType { object, array, string, number, boolean, nullValue }

/// A single node in the parsed JSON tree.
class JsonTreeNode {
  final String? key;
  dynamic rawValue;
  _JsonType type;
  final List<JsonTreeNode> children;
  bool isExpanded;
  final int depth;
  final bool isArrayItem;

  JsonTreeNode({
    required this.key,
    required this.rawValue,
    required this.type,
    required this.children,
    this.isExpanded = true,
    required this.depth,
    this.isArrayItem = false,
  });

  bool get isContainer => type == _JsonType.object || type == _JsonType.array;

  String get collapsedPreview => type == _JsonType.object ? '{ ... }' : '[ ... ]';

  static JsonTreeNode parse(dynamic value,
      {String? key, int depth = 0, bool isArrayItem = false}) {
    if (value is Map<String, dynamic>) {
      final children = <JsonTreeNode>[];
      value.forEach((k, v) {
        children.add(parse(v, key: k, depth: depth + 1));
      });
      return JsonTreeNode(
        key: key,
        rawValue: value,
        type: _JsonType.object,
        children: children,
        isExpanded: depth < 2,
        depth: depth,
        isArrayItem: isArrayItem,
      );
    } else if (value is List<dynamic>) {
      final children = <JsonTreeNode>[];
      for (var i = 0; i < value.length; i++) {
        children.add(
            parse(value[i], key: i.toString(), depth: depth + 1, isArrayItem: true));
      }
      return JsonTreeNode(
        key: key,
        rawValue: value,
        type: _JsonType.array,
        children: children,
        isExpanded: depth < 2,
        depth: depth,
        isArrayItem: isArrayItem,
      );
    } else if (value is String) {
      return JsonTreeNode(
        key: key,
        rawValue: value,
        type: _JsonType.string,
        children: const [],
        depth: depth,
        isArrayItem: isArrayItem,
      );
    } else if (value is num) {
      return JsonTreeNode(
        key: key,
        rawValue: value,
        type: _JsonType.number,
        children: const [],
        depth: depth,
        isArrayItem: isArrayItem,
      );
    } else if (value is bool) {
      return JsonTreeNode(
        key: key,
        rawValue: value,
        type: _JsonType.boolean,
        children: const [],
        depth: depth,
        isArrayItem: isArrayItem,
      );
    } else {
      return JsonTreeNode(
        key: key,
        rawValue: value,
        type: _JsonType.nullValue,
        children: const [],
        depth: depth,
        isArrayItem: isArrayItem,
      );
    }
  }

  /// Recursively serialize node back to pretty-printed JSON.
  String toJsonString({int indent = 0}) {
    final prefix = '  ' * indent;
    final childIndent = '  ' * (indent + 1);

    switch (type) {
      case _JsonType.object:
        if (children.isEmpty) return '{}';
        final items = children
            .map((c) => '$childIndent"${c.key}": ${c.toJsonString(indent: indent + 1)}')
            .join(',\n');
        return '{\n$items\n$prefix}';

      case _JsonType.array:
        if (children.isEmpty) return '[]';
        final items = children
            .map((c) => '$childIndent${c.toJsonString(indent: indent + 1)}')
            .join(',\n');
        return '[\n$items\n$prefix]';

      case _JsonType.string:
        return '"${rawValue.toString().replaceAll('"', '\\"')}"';

      case _JsonType.number:
        return rawValue.toString();

      case _JsonType.boolean:
        return rawValue.toString();

      case _JsonType.nullValue:
        return 'null';
    }
  }

  void collectMatches(String query, List<JsonTreeNode> results,
      {bool caseSensitive = false}) {
    // check key
    if (key != null) {
      final haystack = caseSensitive ? key : key!.toLowerCase();
      final needle = caseSensitive ? query : query.toLowerCase();
      if (haystack.contains(needle)) {
        results.add(this);
        return; // don't double-add if both key and value match
      }
    }
    // check value (string representation)
    final valStr = _valueDisplay;
    final haystack = caseSensitive ? valStr : valStr.toLowerCase();
    final needle = caseSensitive ? query : query.toLowerCase();
    if (haystack.contains(needle)) {
      results.add(this);
      return;
    }
    // recurse children
    for (final child in children) {
      child.collectMatches(query, results, caseSensitive: caseSensitive);
    }
  }

  /// Text representation of the value for display / search.
  String get _valueDisplay {
    switch (type) {
      case _JsonType.string:
        return rawValue as String;
      case _JsonType.number:
      case _JsonType.boolean:
        return rawValue.toString();
      case _JsonType.nullValue:
        return 'null';
      case _JsonType.object:
      case _JsonType.array:
        return collapsedPreview;
    }
  }
}

// ── Controller ────────────────────────────────────────────────────

class JsonTreeEditorController extends ChangeNotifier {
  JsonTreeNode? _root;
  String? _error;

  JsonTreeNode? get root => _root;
  bool get hasError => _error != null;
  String? get error => _error;

  // ── Search state ──────────────────────────────────────────────
  List<JsonTreeNode> _searchResults = [];
  int _searchIndex = -1;

  List<JsonTreeNode> get searchResults => _searchResults;
  int get searchIndex => _searchIndex;
  int get totalMatches => _searchResults.length;
  JsonTreeNode? get currentMatch =>
      _searchResults.isNotEmpty && _searchIndex >= 0 && _searchIndex < _searchResults.length
          ? _searchResults[_searchIndex]
          : null;

  void loadFromString(String jsonString) {
    try {
      final decoded = jsonDecode(jsonString);
      _root = JsonTreeNode.parse(decoded, depth: 0);
      _error = null;
    } catch (e) {
      _root = null;
      _error = 'Invalid JSON: $e';
    }
    _clearSearch();
    notifyListeners();
  }

  String toJsonString() {
    if (_root == null) return '';
    return _root!.toJsonString();
  }

  void expandAll() {
    _root?.children.forEach(_expandRecursive);
    notifyListeners();
  }

  void expandToDepth(int targetDepth) {
    _setExpandDepth(_root, 0, targetDepth);
    notifyListeners();
  }

  void collapseAll() {
    _root?.children.forEach(_collapseRecursive);
    notifyListeners();
  }

  void toggleNode(JsonTreeNode node) {
    node.isExpanded = !node.isExpanded;
    notifyListeners();
  }

  void _expandRecursive(JsonTreeNode node) {
    node.isExpanded = true;
    for (final child in node.children) {
      _expandRecursive(child);
    }
  }

  void _collapseRecursive(JsonTreeNode node) {
    node.isExpanded = false;
    for (final child in node.children) {
      _collapseRecursive(child);
    }
  }

  void _setExpandDepth(JsonTreeNode? node, int depth, int target) {
    if (node == null) return;
    node.isExpanded = depth < target;
    for (final child in node.children) {
      _setExpandDepth(child, depth + 1, target);
    }
  }

  // ── Search ────────────────────────────────────────────────────

  void search(String query, {bool caseSensitive = false}) {
    if (query.isEmpty || _root == null) {
      _clearSearch();
      notifyListeners();
      return;
    }
    _searchResults = [];
    _root!.collectMatches(query, _searchResults, caseSensitive: caseSensitive);
    _searchIndex = _searchResults.isEmpty ? -1 : 0;
    notifyListeners();
  }

  void nextMatch() {
    if (_searchResults.isEmpty) return;
    _searchIndex = (_searchIndex + 1) % _searchResults.length;
    notifyListeners();
  }

  void prevMatch() {
    if (_searchResults.isEmpty) return;
    _searchIndex = (_searchIndex - 1 + _searchResults.length) % _searchResults.length;
    notifyListeners();
  }

  void _clearSearch() {
    _searchResults = [];
    _searchIndex = -1;
  }

  // ── Node mutation ─────────────────────────────────────────────

  void updateNodeValue(JsonTreeNode node, dynamic newValue, _JsonType newType) {
    node.rawValue = newValue;
    node.type = newType;
    notifyListeners();
  }

  bool nodeIsMatch(JsonTreeNode node) => _searchResults.contains(node);
  bool nodeIsCurrentMatch(JsonTreeNode node) => currentMatch == node;
}

// ── Flattened line model ──────────────────────────────────────────

enum _LineType { openBracket, collapsedBracket, leaf }

class _Line {
  final _LineType type;
  final JsonTreeNode node;

  const _Line(this.type, this.node);
}

// ── Widget ────────────────────────────────────────────────────────

class JsonTreeEditorWidget extends StatefulWidget {
  final JsonTreeEditorController controller;

  const JsonTreeEditorWidget({super.key, required this.controller});

  @override
  State<JsonTreeEditorWidget> createState() => _JsonTreeEditorWidgetState();
}

class _JsonTreeEditorWidgetState extends State<JsonTreeEditorWidget> {
  final _scrollCtrl = ScrollController();
  final _lineHeight = 22.0;
  final _indentWidth = 20.0;

  // Editing state
  JsonTreeNode? _editingNode;
  late TextEditingController _editCtrl;
  late FocusNode _editFocus;

  @override
  void initState() {
    super.initState();
    _editCtrl = TextEditingController();
    _editFocus = FocusNode();
    _editFocus.addListener(_onEditFocusChanged);
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    _editCtrl.dispose();
    _editFocus.removeListener(_onEditFocusChanged);
    _editFocus.dispose();
    super.dispose();
  }

  void _onEditFocusChanged() {
    if (!_editFocus.hasFocus) {
      _finishEditing();
    }
  }

  // ── Flatten visible lines ─────────────────────────────────────

  List<_Line> _flattenTree(JsonTreeNode node) {
    final lines = <_Line>[];
    _flattenNode(node, lines);
    return lines;
  }

  void _flattenNode(JsonTreeNode node, List<_Line> lines) {
    if (node.isContainer) {
      if (node.isExpanded) {
        lines.add(_Line(_LineType.openBracket, node));
        for (final child in node.children) {
          _flattenNode(child, lines);
        }
      } else {
        lines.add(_Line(_LineType.collapsedBracket, node));
      }
    } else {
      lines.add(_Line(_LineType.leaf, node));
    }
  }

  // ── Build ─────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        if (ctrl.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                ctrl.error!,
                style: TextStyle(color: Colors.red.shade700, fontFamily: 'monospace'),
              ),
            ),
          );
        }
        if (ctrl.root == null) {
          return const Center(child: Text('No JSON loaded'));
        }

        final lines = _flattenTree(ctrl.root!);
        return Scrollbar(
          controller: _scrollCtrl,
          thumbVisibility: true,
          child: ListView.builder(
            controller: _scrollCtrl,
            itemCount: lines.length,
            itemExtent: _lineHeight,
            itemBuilder: (context, i) => _buildLine(lines[i], ctrl),
          ),
        );
      },
    );
  }

  // ── Build a single line ───────────────────────────────────────

  Widget _buildLine(_Line line, JsonTreeEditorController ctrl) {
    final node = line.node;

    // highlight if match
    final isMatch = ctrl.nodeIsMatch(node);
    final isCurrent = ctrl.nodeIsCurrentMatch(node);

    Color? bgColor;
    if (isCurrent) {
      bgColor = Colors.amber.withValues(alpha: 0.35);
    } else if (isMatch) {
      bgColor = Colors.amber.withValues(alpha: 0.15);
    }

    return GestureDetector(
      onTap: () => _onLineTap(line, ctrl),
      child: Container(
        color: bgColor,
        height: _lineHeight,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: _buildLineContent(line, ctrl),
        ),
      ),
    );
  }

  List<Widget> _buildLineContent(_Line line, JsonTreeEditorController ctrl) {
    final node = line.node;
    final isRoot = node.depth == 0 && node.key == null;
    final indent = node.depth * _indentWidth + (isRoot ? 0 : _indentWidth);

    final widgets = <Widget>[
      SizedBox(width: indent),
    ];

    switch (line.type) {
      case _LineType.openBracket:
        // Expand/collapse button
        widgets.add(_foldBtn(true, () => ctrl.toggleNode(node)));
        if (!isRoot) {
          widgets.add(_keyLabel(node));
          widgets.add(_sep(': '));
        }
        widgets.add(_bracket(node.type == _JsonType.object ? '{' : '['));
        break;

      case _LineType.collapsedBracket:
        widgets.add(_foldBtn(false, () => ctrl.toggleNode(node)));
        if (!isRoot) {
          widgets.add(_keyLabel(node));
          widgets.add(_sep(': '));
        }
        widgets.add(_bracket(node.collapsedPreview));
        break;

      case _LineType.leaf:
        if (!isRoot) {
          widgets.add(_keyLabel(node));
          widgets.add(_sep(': '));
        }
        // Check if this node is being edited
        if (_editingNode == node) {
          widgets.add(Expanded(child: _editField()));
        } else {
          widgets.add(_valueWidget(node, ctrl));
        }
        break;
    }

    return widgets;
  }

  /// Small clickable fold/unfold icon.
  Widget _foldBtn(bool expanded, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: 18,
        height: _lineHeight,
        alignment: Alignment.center,
        child: Icon(
          expanded ? Icons.arrow_drop_down : Icons.arrow_right,
          size: 18,
          color: Colors.grey.shade600,
        ),
      ),
    );
  }

  Widget _keyLabel(JsonTreeNode node) {
    if (node.isArrayItem) {
      return Text(
        '${node.key}',
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: 12,
          color: Colors.grey.shade500,
          fontStyle: FontStyle.italic,
          height: 1.2,
        ),
      );
    }
    return Text(
      '"${node.key}"',
      style: TextStyle(
        fontFamily: 'monospace',
        fontSize: 12,
        color: const Color(0xFF569CD6),
        height: 1.2,
      ),
    );
  }

  Widget _sep(String s) {
    return Text(
      s,
      style: TextStyle(
        fontFamily: 'monospace',
        fontSize: 12,
        color: Colors.grey.shade600,
        height: 1.2,
      ),
    );
  }

  Widget _bracket(String text) {
    return Text(
      text,
      style: TextStyle(
        fontFamily: 'monospace',
        fontSize: 12,
        color: Colors.grey.shade700,
        height: 1.2,
      ),
    );
  }

  Widget _valueWidget(JsonTreeNode node, JsonTreeEditorController ctrl) {
    Color color;
    String text;

    switch (node.type) {
      case _JsonType.string:
        color = const Color(0xFFCE9178);
        text = '"${node.rawValue}"';
      case _JsonType.number:
        color = const Color(0xFFB5CEA8);
        text = node.rawValue.toString();
      case _JsonType.boolean:
        color = const Color(0xFF569CD6);
        text = node.rawValue.toString();
      case _JsonType.nullValue:
        color = Colors.grey.shade500;
        text = 'null';
      case _JsonType.object:
      case _JsonType.array:
        color = Colors.grey.shade700;
        text = node.rawValue?.toString() ?? '';
    }

    return GestureDetector(
      onTap: () => _startEditing(node),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: 12,
          color: color,
          height: 1.2,
        ),
      ),
    );
  }

  // ── Inline editing ────────────────────────────────────────────

  void _startEditing(JsonTreeNode node) {
    if (node.isContainer) return;

    _editingNode = node;
    String currentText;
    if (node.type == _JsonType.string) {
      currentText = node.rawValue as String;
    } else if (node.type == _JsonType.nullValue) {
      currentText = 'null';
    } else {
      currentText = node.rawValue.toString();
    }
    _editCtrl.text = currentText;
    _editCtrl.selection = TextSelection.collapsed(offset: currentText.length);
    _editFocus.requestFocus();
    setState(() {});
  }

  void _finishEditing() {
    final node = _editingNode;
    _editingNode = null;
    if (node == null) return;
    final text = _editCtrl.text;
    final parsed = _parseEditedValue(text);
    widget.controller.updateNodeValue(node, parsed.value, parsed.type);
    setState(() {});
  }

  Widget _editField() {
    return SizedBox(
      height: _lineHeight,
      child: TextField(
        controller: _editCtrl,
        focusNode: _editFocus,
        style: const TextStyle(fontFamily: 'monospace', fontSize: 12, height: 1.2),
        decoration: const InputDecoration(
          isDense: true,
          contentPadding: EdgeInsets.symmetric(vertical: 2, horizontal: 4),
          border: OutlineInputBorder(),
        ),
        onSubmitted: (_) => _finishEditing(),
      ),
    );
  }

  /// Parse a user-typed string back into a typed JSON value.
  ({dynamic value, _JsonType type}) _parseEditedValue(String text) {
    final t = text.trim();
    if (t == 'null') {
      return (value: null, type: _JsonType.nullValue);
    }
    if (t == 'true') {
      return (value: true, type: _JsonType.boolean);
    }
    if (t == 'false') {
      return (value: false, type: _JsonType.boolean);
    }
    // try number
    final intVal = int.tryParse(t);
    if (intVal != null) {
      return (value: intVal, type: _JsonType.number);
    }
    final doubleVal = double.tryParse(t);
    if (doubleVal != null) {
      return (value: doubleVal, type: _JsonType.number);
    }
    // fallback to string
    return (value: t, type: _JsonType.string);
  }

  void _onLineTap(_Line line, JsonTreeEditorController ctrl) {
    // If we're editing, finish
    if (_editingNode != null) {
      _finishEditing();
      return;
    }
    // Toggle containers on tap anywhere on the line
    if (line.node.isContainer) {
      ctrl.toggleNode(line.node);
    }
  }
}
