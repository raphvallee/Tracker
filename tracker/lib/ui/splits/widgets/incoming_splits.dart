import 'dart:async';

import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:forui/forui.dart';
import 'package:tracker/data/services/incoming_shares.dart';
import 'package:tracker/ui/splits/widgets/import_split_page.dart';

/// Opens splits the system hands the app (a `.tracksplit` file from
/// AirDrop, Quick Share or a chat, or a QR code's link) on the Import page.
/// Wraps the app's home, under the navigator and the toaster.
class IncomingSplits extends StatefulWidget {
  const IncomingSplits({super.key, this.shares, required this.child});

  /// The system's shares; one for the whole app when null.
  final IncomingShares? shares;
  final Widget child;

  static final _shared = IncomingShares();

  @override
  State<IncomingSplits> createState() => _IncomingSplitsState();
}

class _IncomingSplitsState extends State<IncomingSplits> {
  StreamSubscription<Uint8List?>? _subscription;

  @override
  void initState() {
    super.initState();
    // After the first frame: the tabs the Import page opens in exist then.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _subscription = (widget.shares ?? IncomingSplits._shared).files.listen((
        bytes,
      ) {
        if (!mounted) return;
        if (bytes != null) {
          unawaited(openSharedSplitFile(context, bytes));
          return;
        }
        showFToast(
          context: context,
          title: const Text('Could not open the file.'),
          duration: const Duration(seconds: 4),
        );
      });
    });
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
