import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/session_summary.dart';
import 'package:tracker/domain/services/split_share.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/file_export.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/sheet_surface.dart';

import 'split_qr_code.dart';

/// The type a shared split file is sent with.
const splitMimeType = 'application/vnd.tracker.split';

/// "3 days, 17 exercises, 58 sets", or for several splits how many.
String bundleSummary(SplitBundle bundle) {
  if (bundle.splits.length > 1) {
    final names = bundle.splits.map((s) => s.title).toList();
    return names.length <= 3
        ? names.join(', ')
        : '${names.take(2).join(', ')} and ${names.length - 2} more';
  }
  final split = bundle.splits.single;
  return '${_count(split.days.length, 'day')}, '
      '${_count(split.exerciseCount, 'exercise')}, '
      '${setCountsLabel(split.workingSetCount, split.warmupCount)}';
}

String _count(int n, String noun) => '$n ${n == 1 ? noun : '${noun}s'}';

/// Shares [splits] with a friend: as a file through the system share sheet
/// (AirDrop, Quick Share, any chat), as a QR code to scan side by side, or
/// as text to paste in a chat. Only the plan travels.
Future<void> showShareSplitSheet(
  BuildContext context, {
  required List<WorkoutSplit> splits,
}) async {
  // Read at once, so the sheet opens on the tap.
  final repo = RepositoryScope.maybeOf(context);
  final library = <int, Exercise>{
    for (final exercise in repo?.exercises.getAllSync() ?? <Exercise>[])
      exercise.id: exercise,
  };
  final bundle = SplitBundle.of(splits, library);
  final link = bundle.toLink();
  final fitsQrCode = link.length <= maxQrLinkLength;
  // Ready by the time the code is asked for. A faster tap, or a failure
  // here, leaves it to the page.
  QrGrid? code;
  if (fitsQrCode) {
    QrGrid.make(link).then((made) => code = made).ignore();
  }
  final fits = bundle.fitsShare;
  await showFSheet<void>(
    context: context,
    side: .btt,
    useRootNavigator: true,
    mainAxisMaxRatio: 0.9,
    builder: (sheetContext) => _ShareSheet(
      bundle: bundle,
      fitsQrCode: fits && fitsQrCode,
      fits: fits,
      code: () => code,
      host: context,
    ),
  );
}

class _ShareSheet extends StatelessWidget {
  const _ShareSheet({
    required this.bundle,
    required this.fitsQrCode,
    required this.fits,
    required this.code,
    required this.host,
  });

  final SplitBundle bundle;

  /// Whether [bundle] fits in a QR code; the row says why not otherwise.
  final bool fitsQrCode;

  /// Whether [bundle] is small enough to be shared at all.
  final bool fits;

  /// [bundle]'s QR code, once it is worked out.
  final QrGrid? Function() code;

  /// Where the QR page is pushed and toasts are shown, once the sheet is
  /// gone.
  final BuildContext host;

  Future<void> _send(BuildContext context) async {
    Navigator.of(context).pop();
    if (!host.mounted) return;
    try {
      await shareOrSaveFile(
        host,
        name: '${fileNameOf(bundle.label)}.$splitFileExtension',
        bytes: utf8.encode(bundle.toFileText()),
        mimeType: splitMimeType,
        title: bundle.label,
      );
    } catch (error, stackTrace) {
      AppLog.error('share-split', error, stackTrace);
      if (host.mounted) {
        showFToast(
          context: host,
          title: const Text('Could not share the split.'),
          description: Text(
            fitsQrCode
                ? 'Try Show QR code or Copy as text.'
                : 'Try Copy as text.',
          ),
          duration: const Duration(seconds: 4),
        );
      }
    }
  }

  void _showQr(BuildContext context) {
    Navigator.of(context).pop();
    if (!host.mounted) return;
    unawaited(pushTo(host, SplitQrPage(bundle: bundle, code: code())));
  }

  Future<void> _copy(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: bundle.toMessage()));
    if (context.mounted) Navigator.of(context).pop();
    if (host.mounted) {
      showFToast(
        context: host,
        title: const Text('Copied'),
        description: const Text(
          'Paste it in a chat. Your friend copies the whole message and '
          'pastes it in Tracker.',
        ),
        duration: const Duration(seconds: 4),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final muted = theme.colors.mutedForeground;
    final single = bundle.splits.length == 1 ? bundle.splits.single : null;
    return SheetSurface(
      scrollable: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            'Share ${bundle.label}',
            style: theme.typography.body.lg.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            bundleSummary(bundle),
            style: theme.typography.body.xs.copyWith(color: muted),
          ),
          if (single != null && single.days.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final day in single.days)
                  FBadge(
                    variant: .outline,
                    child: Text('${day.title} · ${day.items.length}'),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          if (!fits) ...[
            Text(
              bundle.splits.length == 1
                  ? 'Too big to share. Delete some days or shorten the '
                        'instructions.'
                  : 'Too big to share at once. Share one split at a time.',
              style: theme.typography.body.sm.copyWith(
                color: theme.colors.error,
              ),
            ),
            const SizedBox(height: 8),
          ],
          ItemCard(
            divider: .full,
            children: <FItem>[
              FItem(
                enabled: fits,
                prefix: const Icon(FLucideIcons.share),
                title: Text(canShareFiles ? 'Send' : 'Save as a file'),
                subtitle: wrappingText(
                  canShareFiles
                      // Quick Share is a product name.
                      // ignore: tracker_lints/sentence_case
                      ? 'AirDrop, Quick Share, Messages, WhatsApp...'
                      : 'A .$splitFileExtension file to send any way you '
                            'like',
                ),
                onPress: () => _send(context),
              ),
              FItem(
                enabled: fitsQrCode,
                prefix: const Icon(FLucideIcons.qrCode),
                title: const Text('Show QR code'),
                // The reason stays readable while the row is greyed out.
                subtitle: fitsQrCode
                    ? wrappingText('Their phone scans it, no network needed')
                    : !fits
                    ? null
                    : DefaultTextStyle.merge(
                        style: TextStyle(color: muted),
                        child: wrappingText(
                          'Too much to fit in a QR code. Use '
                          '${canShareFiles ? 'Send' : 'Save as a file'}'
                          // Copy is the row's name.
                          // ignore: tracker_lints/sentence_case
                          ' or Copy as text.',
                        ),
                      ),
                onPress: () => _showQr(context),
              ),
              FItem(
                enabled: fits,
                prefix: const Icon(FLucideIcons.copy),
                title: const Text('Copy as text'),
                subtitle: fits
                    ? wrappingText(
                        'Paste it in any chat, they paste it in Tracker',
                      )
                    : null,
                onPress: () => _copy(context),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Only the plan is shared: days, exercises, set targets and rest '
            'times. Your weights and workouts stay on this device.',
            style: theme.typography.body.xs.copyWith(color: muted),
          ),
        ],
      ),
    );
  }
}

/// A shared split as a QR code, for a friend standing next to you: their
/// Tracker scans it, or their camera opens Tracker with it.
class SplitQrPage extends StatefulWidget {
  const SplitQrPage({super.key, required this.bundle, this.code});

  final SplitBundle bundle;

  /// The code of [bundle]'s link when it is already worked out.
  final QrGrid? code;

  @override
  State<SplitQrPage> createState() => _SplitQrPageState();
}

class _SplitQrPageState extends State<SplitQrPage> {
  /// Null when the link is too long for a QR code.
  late final QrGrid? _code = widget.code ?? _makeCode();

  QrGrid? _makeCode() {
    final link = widget.bundle.toLink();
    return link.length <= maxQrLinkLength ? QrGrid.of(link) : null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final muted = theme.colors.mutedForeground;
    final bundle = widget.bundle;
    final code = _code;
    return CustomScrollView(
      slivers: <Widget>[
        CustomAppBar(context, title: 'Scan to import'),
        SliverToBoxAdapter(
          child: MaxWidth(
            max: 420,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Center(
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        // Scanners read dark on light: white in dark mode too.
                        color: const Color(0xFFFFFFFF),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: theme.colors.border),
                      ),
                      child: code != null
                          ? Semantics(
                              label: 'QR code of ${bundle.label}',
                              child: CustomPaint(
                                size: const Size.square(260),
                                painter: QrGridPainter(code),
                              ),
                            )
                          : SizedBox.square(
                              dimension: 260,
                              child: Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Text(
                                    'Too big for a QR code. Send it as a file '
                                    'or copy it as text instead.',
                                    textAlign: TextAlign.center,
                                    style: theme.typography.body.sm.copyWith(
                                      color: const Color(0xFF404040),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    bundle.label,
                    textAlign: TextAlign.center,
                    style: theme.typography.body.md.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    bundleSummary(bundle),
                    textAlign: TextAlign.center,
                    style: theme.typography.body.xs.copyWith(color: muted),
                  ),
                  const SizedBox(height: 16),
                  FCard(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        'On their phone: Splits, +, Scan a QR code. Or point '
                        'the camera at it, it opens Tracker.',
                        style: theme.typography.body.sm.copyWith(color: muted),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  FButton(
                    variant: .outline,
                    prefix: const Icon(FLucideIcons.copy),
                    onPress: () async {
                      await Clipboard.setData(
                        ClipboardData(text: bundle.toMessage()),
                      );
                      if (!context.mounted) return;
                      showFToast(
                        context: context,
                        title: const Text('Copied'),
                        duration: const Duration(seconds: 3),
                      );
                    },
                    child: const Text('Copy as text instead'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
