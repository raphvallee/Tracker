import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tracker/data/services/app_log.dart';
import 'package:tracker/domain/models/exercise.dart';
import 'package:tracker/domain/models/workout_split.dart';
import 'package:tracker/domain/services/session_summary.dart';
import 'package:tracker/domain/services/split_share.dart';
import 'package:tracker/ui/core/ui/app_button.dart';
import 'package:tracker/ui/core/ui/app_icon.dart';
import 'package:tracker/ui/core/ui/custom_app_bar.dart';
import 'package:tracker/ui/core/ui/custom_route.dart';
import 'package:tracker/ui/core/ui/file_export.dart';
import 'package:tracker/ui/core/ui/item_card.dart';
import 'package:tracker/ui/core/ui/max_width.dart';
import 'package:tracker/ui/core/ui/repository_scope.dart';
import 'package:tracker/ui/core/ui/sheet_surface.dart';
import 'package:tracker/ui/core/ui/shrinking_text.dart';
import 'package:tracker/ui/core/ui/toasts.dart';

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

/// [bundle]'s code, or null when it is too big to be shared. Only what can be
/// shared is compressed: fifty splits at every limit took 18 s.
String? _codeOf(SplitBundle bundle) =>
    bundle.fitsShare ? bundle.toCode() : null;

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
  // Made once, for the three ways of sharing. A plan near the size limit
  // takes a fifth of a second to compress: that one is made off the UI
  // thread, and the sheet opens when it is.
  final code = bundle.isLarge
      ? await compute(_codeOf, bundle)
      : _codeOf(bundle);
  if (!context.mounted) return;
  // A link no QR code holds is not made: it can be megabytes long.
  final link = code != null && code.length < maxQrLinkLength
      ? bundle.toLink(code)
      : null;
  final fitsQrCode = link != null && link.length <= maxQrLinkLength;
  // Ready by the time the code is asked for. A faster tap, or a failure
  // here, leaves it to the page.
  QrGrid? grid;
  if (fitsQrCode) {
    QrGrid.make(link).then((made) => grid = made).ignore();
  }
  await showFSheet<void>(
    context: context,
    side: .btt,
    useRootNavigator: true,
    mainAxisMaxRatio: 0.9,
    builder: (sheetContext) => _ShareSheet(
      bundle: bundle,
      code: code,
      fitsQrCode: fitsQrCode,
      grid: () => grid,
      host: context,
    ),
  );
}

class _ShareSheet extends StatelessWidget {
  const _ShareSheet({
    required this.bundle,
    required this.code,
    required this.fitsQrCode,
    required this.grid,
    required this.host,
  });

  final SplitBundle bundle;

  /// [bundle]'s code, or null when it is too big to be shared at all.
  final String? code;

  /// Whether [bundle] fits in a QR code; the row says why not otherwise.
  final bool fitsQrCode;

  /// [bundle]'s QR code, once it is worked out.
  final QrGrid? Function() grid;

  bool get fits => code != null;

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
        showFailureToast(
          host,
          'Could not share the split.',
          description: fitsQrCode
              ? 'Try Show QR code or Copy as text.'
              : 'Try Copy as text.',
        );
      }
    }
  }

  void _showQr(BuildContext context) {
    Navigator.of(context).pop();
    if (!host.mounted) return;
    unawaited(
      pushTo(host, SplitQrPage(bundle: bundle, code: code, grid: grid())),
    );
  }

  Future<void> _copy(BuildContext context) async {
    var copied = true;
    try {
      await Clipboard.setData(ClipboardData(text: bundle.toMessage(code)));
    } catch (error, stackTrace) {
      // Android's clipboard refuses a text of about a megabyte.
      AppLog.error('copy-split', error, stackTrace);
      copied = false;
    }
    if (context.mounted) closeOwnRoute(context);
    if (!host.mounted) return;
    if (copied) {
      showToast(
        host,
        'Copied',
        description:
            'Paste it in a chat. Your friend copies the whole message and '
            'pastes it in Tracker.',
      );
    } else {
      showFailureToast(
        host,
        'Could not copy the split.',
        description: canShareFiles ? 'Try Send.' : 'Try Save as a file.',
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
                  ? 'Too big to share. Delete some days or sets, or shorten '
                        'the texts.'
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
                prefix: const AppIcon(FLucideIcons.share),
                title: NameText(canShareFiles ? 'Send' : 'Save as a file'),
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
                prefix: const AppIcon(FLucideIcons.qrCode),
                title: const NameText('Show QR code'),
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
                prefix: const AppIcon(FLucideIcons.copy),
                title: const NameText('Copy as text'),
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
  const SplitQrPage({super.key, required this.bundle, this.code, this.grid});

  final SplitBundle bundle;

  /// [bundle]'s code and the QR code of its link, when they are already made.
  final String? code;
  final QrGrid? grid;

  @override
  State<SplitQrPage> createState() => _SplitQrPageState();
}

class _SplitQrPageState extends State<SplitQrPage> {
  late final String _code = widget.code ?? widget.bundle.toCode();

  /// Null when the link is too long for a QR code.
  late final QrGrid? _grid = widget.grid ?? _makeGrid();

  QrGrid? _makeGrid() {
    final link = widget.bundle.toLink(_code);
    return link.length <= maxQrLinkLength ? QrGrid.of(link) : null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final muted = theme.colors.mutedForeground;
    final bundle = widget.bundle;
    final grid = _grid;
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
                      child: grid != null
                          ? Semantics(
                              label: 'QR code of ${bundle.label}',
                              child: CustomPaint(
                                size: const Size.square(260),
                                painter: QrGridPainter(grid),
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
                                      // ignore: hig_lints/hardcoded_color, the card is white in both looks.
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
                        'On their phone: Splits, New, Import shared split, '
                        'Scan a QR code. Or point the camera at it, it opens '
                        'Tracker.',
                        style: theme.typography.body.sm.copyWith(color: muted),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  AppButton.secondary(
                    prefix: FLucideIcons.copy,
                    label: 'Copy as text instead',
                    onPress: () async {
                      try {
                        await Clipboard.setData(
                          ClipboardData(text: bundle.toMessage(_code)),
                        );
                      } catch (error, stackTrace) {
                        AppLog.error('copy-split', error, stackTrace);
                        if (!context.mounted) return;
                        showFailureToast(context, 'Could not copy the split.');
                        return;
                      }
                      if (!context.mounted) return;
                      showToast(
                        context,
                        'Copied',
                        duration: const Duration(seconds: 3),
                      );
                    },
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
