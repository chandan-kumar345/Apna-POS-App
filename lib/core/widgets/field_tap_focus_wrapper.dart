import 'package:flutter/material.dart';

/// Wraps a custom-decorated text field container so tapping anywhere in its
/// padding, borders, label, or prefix area focuses the child [EditableText]
/// and opens the soft keyboard instead of bubbling up to an outer unfocus handler.
class FieldTapFocusWrapper extends StatelessWidget {
  static const Object hitTestMarker = _FieldTapFocusMarker();

  final Widget child;
  final FocusNode? focusNode;

  const FieldTapFocusWrapper({
    super.key,
    required this.child,
    this.focusNode,
  });

  void _focusInnerField(BuildContext context) {
    final explicitNode = focusNode;
    if (explicitNode != null && explicitNode.canRequestFocus) {
      explicitNode.requestFocus();
    }

    EditableTextState? targetEditable;
    void visit(Element element) {
      if (targetEditable != null) return;
      if (element is StatefulElement && element.state is EditableTextState) {
        final state = element.state as EditableTextState;
        if (!state.widget.readOnly && state.widget.focusNode.canRequestFocus) {
          targetEditable = state;
          return;
        }
      }
      element.visitChildren(visit);
    }

    context.visitChildElements(visit);
    targetEditable?.requestKeyboard();
  }

  @override
  Widget build(BuildContext context) {
    return MetaData(
      metaData: hitTestMarker,
      behavior: HitTestBehavior.translucent,
      child: GestureDetector(
        excludeFromSemantics: true,
        behavior: HitTestBehavior.opaque,
        onTap: () => _focusInnerField(context),
        child: child,
      ),
    );
  }
}

class _FieldTapFocusMarker {
  const _FieldTapFocusMarker();
}
