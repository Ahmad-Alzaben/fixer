import 'package:fixer/core/theme/app_theme.dart';
import 'package:fixer/core/widgets/stale_inset_guard.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Ways to close the keyboard, for every screen and dialog in the app.
///
/// - Tapping anywhere that doesn't handle the tap itself (empty space,
///   labels, card backgrounds) closes it. Buttons, fields and scrolling
///   keep working as before.
/// - On iOS a "Done" bar sits on top of the keyboard while a text field is
///   focused, because the iOS number keyboard has no key that closes it.
class KeyboardDismiss extends StatefulWidget {
  const KeyboardDismiss({required this.child, super.key});

  final Widget child;

  /// Height of the iOS "Done" bar.
  static const barHeight = 44.0;

  @override
  State<KeyboardDismiss> createState() => _KeyboardDismissState();
}

class _KeyboardDismissState extends State<KeyboardDismiss> {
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

  static void _closeKeyboard() => FocusManager.instance.primaryFocus?.unfocus();

  @override
  Widget build(BuildContext context) {
    final child = GestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      onTap: _closeKeyboard,
      child: widget.child,
    );

    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    final showBar =
        defaultTargetPlatform == TargetPlatform.iOS &&
        keyboard > 0 &&
        isTextFieldFocused();
    final accent = Theme.of(context).colorScheme.primary;
    return Stack(
      children: [
        // Always the same widgets around the child, bar or no bar: a change
        // here would recreate the router (see [StaleInsetGuard]).
        Positioned.fill(
          child: MediaQuery(
            // Screens make room for the bar as if the keyboard were taller,
            // so the focused field is never hidden behind it.
            data: showBar
                ? media.copyWith(
                    viewInsets: media.viewInsets.copyWith(
                      bottom: keyboard + KeyboardDismiss.barHeight,
                    ),
                  )
                : media,
            child: child,
          ),
        ),
        if (showBar)
          Positioned(
            left: 0,
            right: 0,
            bottom: keyboard,
            height: KeyboardDismiss.barHeight,
            child: Material(
              color: AppColors.surface,
              shape: const Border(top: BorderSide(color: AppColors.outline)),
              child: Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _closeKeyboard,
                  style: TextButton.styleFrom(foregroundColor: accent),
                  child: const Text(
                    'Done',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
