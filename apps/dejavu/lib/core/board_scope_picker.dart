import 'dart:async';

import 'package:dejavu_ui/dejavu_ui.dart';
import 'package:flutter/services.dart';
import 'package:forum_core/forum_core.dart';
import 'package:material_ui/material_ui.dart';

class BoardScopePicker extends StatefulWidget {
  const BoardScopePicker({
    required this.catalog,
    required this.scope,
    required this.onChanged,
    this.allLabel = '全部版块',
    this.activeVariant = EditorialButtonVariant.ai,
    super.key,
  });

  final BoardCatalog catalog;
  final BoardScope scope;
  final ValueChanged<BoardScope>? onChanged;
  final String allLabel;
  final EditorialButtonVariant activeVariant;

  @override
  State<BoardScopePicker> createState() => _BoardScopePickerState();
}

class _BoardScopePickerState extends State<BoardScopePicker> {
  bool _multiple = false;

  void _select(String id) {
    if (!_multiple) {
      widget.onChanged!(BoardScope.only([id]));
      return;
    }
    final next = {...?widget.scope.ids};
    if (next.contains(id)) {
      if (next.length == 1) return;
      next.remove(id);
    } else {
      next.add(id);
    }
    widget.onChanged!(BoardScope.only(next));
  }

  @override
  Widget build(BuildContext context) {
    Widget button(String label, bool active, VoidCallback action) =>
        EditorialButton(
          label: label,
          compact: true,
          variant: active
              ? widget.activeVariant
              : EditorialButtonVariant.subtle,
          onPressed: widget.onChanged == null
              ? null
              : () {
                  unawaited(HapticFeedback.selectionClick());
                  action();
                },
        );
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        button(widget.allLabel, widget.scope.isAll, () {
          setState(() => _multiple = false);
          widget.onChanged!(const BoardScope.all());
        }),
        for (final board in widget.catalog.boards)
          button(
            board.name,
            widget.scope.ids?.contains(board.id) ?? false,
            () => _select(board.id),
          ),
        if (widget.catalog.boards.length > 1)
          button(
            _multiple ? '完成多选' : '多选',
            _multiple,
            () => setState(() => _multiple = !_multiple),
          ),
      ],
    );
  }
}
