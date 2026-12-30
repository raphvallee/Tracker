import 'dart:async';

import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:tracker/data/services/incoming_shares.dart';
import 'package:tracker/ui/core/ui/toasts.dart';
import 'package:tracker/ui/splits/widgets/import_split_page.dart';

/// Opens splits the system hands the app (a `.tracksplit` file from
/// AirDrop, Quick Share or a chat, or a QR code's link) on the Import page.
/// Wraps the app's home, under the navigator and the toaster.
class IncomingSplits extends StatefulWidget {
  const IncomingSplits({
    super.key,
    this.shares,
    this.after,
    required this.child,
  });

  /// The system's shares; one for the whole app when null.
  final IncomingShares? shares;

  /// What has to be over before a split may open, as it would open under it.
  final Future<void>? after;
  final Widget child;

  static final _shared = IncomingShares();

  @override
  State<IncomingSplits> createState() => _IncomingSplitsState();
}

class _IncomingSplitsState extends State<IncomingSplits> {
  StreamSubscription<void>? _subscription;

  @override
  void initState() {
    super.initState();
    // After the first frame: the tabs the Import page opens in exist then.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (widget.after case final after?) await after;
      if (!mounted) return;
      _subscription = (widget.shares ?? IncomingSplits._shared).files
          .asyncMap(_open)
          .listen(null);
    });
  }

  /// One at a time: reading a hostile one takes a hundred megabytes, and 40 of
  /// them at once took a gigabyte.
  Future<void> _open(Uint8List? bytes) async {
    if (!mounted) return;
    if (bytes != null) return openSharedSplitFile(context, bytes);
    showFailureToast(context, 'Could not open the file.');
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
