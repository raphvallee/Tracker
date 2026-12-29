import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:tracker/domain/services/split_share.dart';
import 'package:tracker/ui/core/ui/icon_button.dart';

/// Whether this device can scan a QR code with its camera.
bool get canScanSplits =>
    defaultTargetPlatform == TargetPlatform.android ||
    defaultTargetPlatform == TargetPlatform.iOS;

/// The camera, looking for a split's QR code (shown under Share on the
/// friend's phone). Pops with the code's text once it finds one.
class ScanSplitPage extends StatefulWidget {
  const ScanSplitPage({super.key});

  @override
  State<ScanSplitPage> createState() => _ScanSplitPageState();
}

class _ScanSplitPageState extends State<ScanSplitPage> {
  final _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );
  bool _done = false;
  bool _wrongCode = false;

  /// What to aim, and at what: nothing without a camera to aim.
  Widget _whileScanning(Widget child) => ValueListenableBuilder(
    valueListenable: _controller,
    builder: (context, camera, child) =>
        camera.error == null ? child! : const SizedBox.shrink(),
    child: child,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    // The camera still sees codes while the page slides away: a pop then would
    // take the page under it, and leave the app with none.
    if (_done || !(ModalRoute.isCurrentOf(context) ?? false)) return;
    for (final barcode in capture.barcodes) {
      final text = barcode.rawValue;
      if (text == null) continue;
      if (looksLikeSharedSplit(text)) {
        _done = true;
        Navigator.of(context).pop(text);
        return;
      }
      if (!_wrongCode) setState(() => _wrongCode = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    const white = Color(0xFFFFFFFF);
    return ColoredBox(
      color: const Color(0xFF000000),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error) => Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  error.errorCode == MobileScannerErrorCode.permissionDenied
                      ? 'Tracker needs the camera to scan a split. Allow it '
                            'in Settings, or ask your friend to copy it as '
                            'text.'
                      : 'The camera cannot start. Ask your friend to send '
                            'the split or copy it as text.',
                  textAlign: TextAlign.center,
                  style: theme.typography.body.sm.copyWith(color: white),
                ),
              ),
            ),
          ),
          _whileScanning(
            Center(
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  border: Border.all(color: white, width: 2),
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(
                    children: <Widget>[
                      AppIconButton(
                        icon: FLucideIcons.x,
                        tooltip: 'Close',
                        color: white,
                        onPress: () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                _whileScanning(
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
                    child: Text(
                      _wrongCode
                          ? "That code isn't a Tracker split."
                          : 'Point at the QR code on your friend\'s phone',
                      textAlign: TextAlign.center,
                      style: theme.typography.body.sm.copyWith(
                        color: white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
