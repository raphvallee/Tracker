import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';

/// Says that part of a page could not be read, with Retry beside it.
class LoadError extends StatelessWidget {
  const LoadError({super.key, required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => FCard(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: <Widget>[
          const Icon(FLucideIcons.circleAlert),
          const SizedBox(width: 12),
          // The tabs' own text style has no room between lines.
          Expanded(child: Text(message, style: const TextStyle(height: 1.3))),
          const SizedBox(width: 12),
          FButton(
            variant: .outline,
            size: .sm,
            mainAxisSize: .min,
            onPress: onRetry,
            child: const Text('Retry'),
          ),
        ],
      ),
    ),
  );
}
