import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/app_state.dart';
import '../models/models.dart';
import 'theme.dart';
import 'txn_sheet.dart';

/// More → Categories: every category with its badge. Custom categories can be edited (name, colour,
/// icon) and deleted; built-in ones renamed and hidden from the pickers (owner report, 2026-11-06).
class CategoriesPage extends StatelessWidget {
  const CategoriesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<AppState>();
    final t = AppTokens.of(context);
    final builtins = s.categories.where((c) => AppState.isBuiltinCategory(c.id)).toList();

    String count(SpendCategory c) {
      final n = s.paymentCount(c.id);
      return n == 1 ? '1 payment' : '$n payments';
    }

    Widget tile(SpendCategory c) {
      final hidden = s.hiddenCategories.contains(c.id);
      final original = defaultCategories.where((d) => d.id == c.id).firstOrNull;
      return GlassListTile(
        icon: c.iconData,
        color: t.catColor(c),
        title: c.name,
        subtitle: [
          count(c),
          if (hidden) 'hidden from pickers',
          if (original != null && original.name != c.name) 'was ${original.name}',
        ].join(' · '),
        trailing: hidden ? Icon(Icons.visibility_off_outlined, size: 20, color: t.textLo) : null,
        onTap: c.id == uncategorized ? null : () => showCategoryEditor(context, s, c),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Categories')),
      floatingActionButton: GradientIconButton(
        icon: Icons.add,
        tooltip: 'Add category',
        onPressed: () => showCategoryEditor(context, s, null),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          AppTokens.s4,
          AppTokens.s2,
          AppTokens.s4,
          MediaQuery.paddingOf(context).bottom + 96,
        ),
        children: [
          GlassSection(
            title: 'Your categories',
            children: [
              if (s.customCategories.isEmpty)
                GlassListTile(
                  icon: Icons.add,
                  title: 'Add a category',
                  subtitle: 'Your own categories can be edited and deleted',
                  onTap: () => showCategoryEditor(context, s, null),
                )
              else
                for (final c in s.customCategories) tile(c),
            ],
          ),
          const SizedBox(height: AppTokens.s6),
          GlassSection(title: 'Built-in', children: [for (final c in builtins) tile(c)]),
          const SizedBox(height: AppTokens.s4),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.s1),
            child: Text(
              'Built-in categories can be renamed or hidden. A hidden category is not offered when you pick '
              'one, but payments already in it keep it.',
              style: t.body,
            ),
          ),
        ],
      ),
    );
  }
}

/// Adds a category ([cat] null) or edits [cat] in a glass sheet.
Future<void> showCategoryEditor(BuildContext context, AppState s, SpendCategory? cat) => showGlassSheet<void>(
  context: context,
  builder: (_) => CategoryEditor(state: s, category: cat),
);

/// The add/edit sheet's content. A custom or new category has a name, a colour and an icon; a built-in
/// one has a name and (except Other) a "Show in pickers" switch.
class CategoryEditor extends StatefulWidget {
  final AppState state;
  final SpendCategory? category;
  const CategoryEditor({super.key, required this.state, this.category});

  @override
  State<CategoryEditor> createState() => _CategoryEditorState();
}

class _CategoryEditorState extends State<CategoryEditor> {
  late final _name = TextEditingController(text: widget.category?.name);
  late int _color = widget.category?.color ?? AppTokens.categoryPalette.first;
  late String _icon = widget.category?.icon ?? 'category';
  late bool _hidden = widget.state.hiddenCategories.contains(widget.category?.id);
  String? _error;

  /// A save is running: a second tap on Save or Add does nothing (review fix, 2026-11-06).
  bool _busy = false;

  SpendCategory? get _cat => widget.category;
  bool get _builtin => _cat != null && AppState.isBuiltinCategory(_cat!.id);
  SpendCategory? get _original => defaultCategories.where((d) => d.id == _cat?.id).firstOrNull;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final s = widget.state;
    final cat = _cat;
    if (name.isEmpty && !_builtin) {
      setState(() => _error = 'Enter a name');
      return;
    }
    if (_busy) return;
    // In setState, so Save shows as disabled while it runs (audit, 2026-11-13).
    setState(() => _busy = true);
    try {
      if (cat == null) {
        await s.addCategory(name, _color, _icon);
      } else if (_builtin) {
        await s.updateCategory(cat.id, name: name);
        if (_hidden != s.hiddenCategories.contains(cat.id)) await s.setCategoryHidden(cat.id, _hidden);
      } else {
        await s.updateCategory(cat.id, name: name, color: _color, icon: _icon);
      }
    } catch (e) {
      // The sheet stays open with the reason, and Save comes back.
      if (mounted) setState(() => _error = 'Could not save: $e');
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _delete() async {
    final cat = _cat;
    if (cat == null) return;
    final deleted = await confirmDeleteCategory(context, widget.state, cat);
    if (deleted && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final cat = _cat;
    final preview = _builtin ? t.catColor(cat!) : t.catColor(SpendCategory(cat?.id ?? '', _name.text, _color, _icon));
    final iconData = categoryIcons[_icon] ?? Icons.category;
    final original = _original;
    Widget label(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(AppTokens.s1, AppTokens.s4, AppTokens.s1, AppTokens.s2),
      child: Text(text, style: t.caption.copyWith(color: t.textMid, letterSpacing: 0.3)),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetHeader(
          icon: iconData,
          color: preview,
          title: cat == null ? 'New category' : 'Edit category',
          subtitle: _builtin ? 'Built-in categories keep their colour and icon.' : null,
        ),
        label('Name'),
        TextField(
          controller: _name,
          autofocus: cat == null,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) => setState(() => _error = null),
          decoration: InputDecoration(hintText: original?.name ?? 'e.g. Pets', errorText: _error),
        ),
        if (original != null && original.name != _name.text.trim())
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.undo, size: 18),
              label: Text('Use "${original.name}"'),
              onPressed: () => setState(() => _name.text = original.name),
            ),
          ),
        if (!_builtin) ...[
          label('Colour'),
          Wrap(
            spacing: AppTokens.s2,
            runSpacing: AppTokens.s2,
            children: [
              for (final (i, col) in AppTokens.categoryPalette.indexed)
                _ColourDot(
                  label: 'Colour ${i + 1}',
                  color: t.categoryColor(col),
                  selected: _color == col,
                  onTap: () => setState(() => _color = col),
                ),
            ],
          ),
          label('Icon'),
          Wrap(
            spacing: AppTokens.s1,
            runSpacing: AppTokens.s1,
            children: [
              for (final e in categoryIcons.entries)
                if (e.key != 'help_outline')
                  IconButton(
                    tooltip: e.key.replaceAll('_', ' '),
                    isSelected: _icon == e.key,
                    style: IconButton.styleFrom(
                      backgroundColor: _icon == e.key ? preview.withValues(alpha: 0.18) : null,
                    ),
                    icon: Icon(e.value, color: _icon == e.key ? preview : t.textMid),
                    onPressed: () => setState(() => _icon = e.key),
                  ),
            ],
          ),
        ],
        if (_builtin && !AppState.fixedCategories.contains(cat!.id)) ...[
          const SizedBox(height: AppTokens.s4),
          GlassSection(
            children: [
              GlassListTile(
                icon: _hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                color: preview,
                title: 'Show in pickers',
                subtitle: _hidden ? 'Hidden. Its payments keep it.' : 'Offered when you pick a category',
                subtitleMaxLines: 3,
                onTap: () => setState(() => _hidden = !_hidden),
                trailing: Switch(value: !_hidden, onChanged: (v) => setState(() => _hidden = !v)),
              ),
            ],
          ),
        ],
        const SizedBox(height: AppTokens.s6),
        GradientButton(label: cat == null ? 'Add category' : 'Save', onPressed: _busy ? null : _save),
        if (cat != null && !_builtin) ...[
          const SizedBox(height: AppTokens.s2),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: t.danger),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Delete category'),
            onPressed: _delete,
          ),
        ],
        TextButton(
          style: TextButton.styleFrom(foregroundColor: t.textMid),
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

class _ColourDot extends StatelessWidget {
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  const _ColourDot({required this.label, required this.color, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color,
            border: Border.all(color: selected ? t.textHi : t.border, width: selected ? 2.5 : 1),
          ),
          child: selected ? Icon(Icons.check, size: 18, color: t.bg) : null,
        ),
      ),
    );
  }
}

/// Asks where custom category [cat]'s payments, remembered payees, tags and budget should go (Other by
/// default), then deletes it. True when it was deleted.
Future<bool> confirmDeleteCategory(BuildContext context, AppState s, SpendCategory cat) async {
  final ok = await showGlassSheet<bool>(
    context: context,
    builder: (_) => DeleteCategorySheet(state: s, category: cat),
  );
  return ok ?? false;
}

class DeleteCategorySheet extends StatefulWidget {
  final AppState state;
  final SpendCategory category;
  const DeleteCategorySheet({super.key, required this.state, required this.category});

  @override
  State<DeleteCategorySheet> createState() => _DeleteCategorySheetState();
}

class _DeleteCategorySheetState extends State<DeleteCategorySheet> {
  String _target = 'other';
  bool _busy = false;

  Future<void> _pick() async {
    final id = await pickCategory(context, widget.state, selected: _target, exclude: {widget.category.id});
    if (id == null || id.isEmpty || !mounted) return;
    setState(() => _target = id);
  }

  Future<void> _delete() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.state.deleteCategory(widget.category.id, moveTo: _target);
    } catch (e) {
      // Leave the sheet usable: the button comes back and the reason shows.
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not delete: $e')));
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    final s = widget.state;
    final id = widget.category.id;
    final payments = s.paymentCount(id);
    final rules = s.payeeRules.values.where((r) => r.category == id).length;
    final tags = s.userTags.values.where((c) => c == id).length;
    final budget = s.budgets.containsKey(id);
    final parts = [
      payments == 1 ? '1 payment' : '$payments payments',
      if (rules > 0) rules == 1 ? '1 remembered payee' : '$rules remembered payees',
      if (tags > 0) tags == 1 ? '1 note tag' : '$tags note tags',
      if (budget) 'its budget',
    ];
    final target = s.cat(_target);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetHeader(
          icon: Icons.delete_outline,
          color: t.danger,
          title: 'Delete "${widget.category.name}"?',
          subtitle: '${parts.join(', ')} will move to the category below.',
        ),
        const SizedBox(height: AppTokens.s6),
        GlassSection(
          title: 'Move to',
          children: [
            GlassListTile(
              icon: target.iconData,
              color: t.catColor(target),
              title: target.name,
              subtitle: 'Tap to choose another category',
              onTap: _pick,
            ),
          ],
        ),
        const SizedBox(height: AppTokens.s6),
        FilledButton.icon(
          // The button theme's text style has no font family; start from labelLarge as txn_edit_screen's
          // dropdown does (without it the test renderer draws boxes).
          style: FilledButton.styleFrom(
            backgroundColor: t.danger,
            textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: 15, fontWeight: t.title.fontWeight),
          ),
          icon: const Icon(Icons.delete_outline),
          label: const Text('Delete and move'),
          onPressed: _busy ? null : _delete,
        ),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: t.textMid),
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}
