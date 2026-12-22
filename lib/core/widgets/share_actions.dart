import 'package:fixer/core/platform/share_gateway.dart';
import 'package:fixer/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// "Copy" and "Share" buttons for a plain-text summary.
class ShareActions extends ConsumerWidget {
  const ShareActions({required this.text, this.subject, super.key});

  final String text;
  final String? subject;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gateway = ref.read(shareGatewayProvider);
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            icon: const Icon(Icons.copy),
            label: const Text('Copy'),
            onPressed: () async {
              await gateway.copy(text);
              if (!context.mounted) return;
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(const SnackBar(content: Text('Results copied')));
            },
          ),
        ),
        const SizedBox(width: Gap.m),
        Expanded(
          // Builder gives the button's own context, so the share sheet can
          // be anchored to it (required on iPad).
          child: Builder(
            builder: (buttonContext) => FilledButton.icon(
              icon: const Icon(Icons.share),
              label: const Text('Share'),
              onPressed: () {
                final box = buttonContext.findRenderObject() as RenderBox?;
                gateway.share(
                  text,
                  subject: subject,
                  origin: box == null
                      ? null
                      : box.localToGlobal(Offset.zero) & box.size,
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
