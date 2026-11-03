import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';

import '../../design_system/ds_provider.dart';
import '../../design_system/primitives/ds_text.dart';

/// Single-line text field (the app has no Material TextField).
class PlainInput extends StatefulWidget {
  final TextEditingController controller;
  final String? hint;
  final bool number;
  final bool phone;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  const PlainInput({
    super.key,
    required this.controller,
    this.hint,
    this.number = false,
    this.phone = false,
    this.onChanged,
    this.onSubmitted,
  });

  @override
  State<PlainInput> createState() => PlainInputState();
}

class PlainInputState extends State<PlainInput> {
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onText);
  }

  @override
  void didUpdateWidget(PlainInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onText);
      widget.controller.addListener(_onText);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onText);
    _focus.dispose();
    super.dispose();
  }

  // Rebuild to show/hide the hint as text comes and goes.
  void _onText() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final ds = DSProvider.of(context);
    final rtl = ds.textDirection == TextDirection.rtl;
    return GestureDetector(
      onTap: _focus.requestFocus,
      child: Container(
        padding: EdgeInsetsDirectional.symmetric(
            horizontal: ds.spacing.md, vertical: ds.spacing.sm),
        decoration: BoxDecoration(
          color: ds.colors.surfaceAlt,
          borderRadius: BorderRadius.circular(ds.radii.medium),
          border: Border.all(color: ds.colors.border, width: 1.2),
        ),
        child: Stack(
          children: [
            if (widget.hint != null && widget.controller.text.isEmpty)
              Positioned.fill(
                child: IgnorePointer(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: DSText(widget.hint!,
                        role: DSTextRole.body,
                        color: ds.colors.textMuted,
                        maxLines: 1),
                  ),
                ),
              ),
            EditableText(
              controller: widget.controller,
              focusNode: _focus,
              style: ds.typography.body.copyWith(color: ds.colors.textPrimary),
              cursorColor: ds.colors.primary,
              backgroundCursorColor: ds.colors.textMuted,
              keyboardType: widget.number
                  ? const TextInputType.numberWithOptions(decimal: true)
                  : widget.phone
                      ? TextInputType.phone
                      : TextInputType.text,
              textInputAction: widget.onSubmitted != null
                  ? TextInputAction.search
                  : TextInputAction.done,
              maxLines: 1,
              onChanged: widget.onChanged,
              onSubmitted: widget.onSubmitted,
              textAlign: rtl ? TextAlign.right : TextAlign.left,
            ),
          ],
        ),
      ),
    );
  }
}
