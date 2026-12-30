import 'package:flutter/widgets.dart';

/// Whether a text field has keyboard focus (only then can a keyboard be open).
bool isTextFieldFocused() {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return false;
  return context.widget is EditableText ||
      context.findAncestorWidgetOfExactType<EditableText>() != null;
}

/// Ignores keyboard space reported by the system while no text field has
/// focus.
///
/// Some Android devices (seen on Samsung) keep reporting the keyboard's
/// height after the user leaves and returns to the app, although the
/// keyboard is closed. Every screen then shrinks as if a keyboard covered
/// it. A keyboard can only be open for a focused text field, so without one
/// the reported space must be stale.
class StaleInsetGuard extends StatefulWidget {
  const StaleInsetGuard({required this.child, super.key});

  final Widget child;

  @override
  State<StaleInsetGuard> createState() => _StaleInsetGuardState();
}

class _StaleInsetGuardState extends State<StaleInsetGuard> {
  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_focusChanged);
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_focusChanged);
    super.dispose();
  }

  void _focusChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final stale = media.viewInsets.bottom != 0 && !isTextFieldFocused();
    // Always the same widgets around the child: adding or removing one here
    // would recreate the router, which then loses what a screen was opened
    // with (the scanned photo, the template being edited).
    return MediaQuery(
      data: stale
          ? media.copyWith(viewInsets: media.viewInsets.copyWith(bottom: 0))
          : media,
      child: widget.child,
    );
  }
}
