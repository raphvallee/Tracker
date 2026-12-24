import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// The squares of a link's QR code. Working them out weighs eight ways to mask
/// the code, which is too long for a frame: the share sheet has it done off the
/// UI thread ([make]) before anybody asks for the code.
class QrGrid {
  const QrGrid._(this.size, this._dark);

  factory QrGrid.of(String link) {
    final image = QrImage(
      QrCode.fromData(data: link, errorCorrectLevel: QrErrorCorrectLevel.L),
    );
    final size = image.moduleCount;
    return QrGrid._(size, [
      for (var row = 0; row < size; row++)
        for (var column = 0; column < size; column++) image.isDark(row, column),
    ]);
  }

  static Future<QrGrid> make(String link) => compute(QrGrid.of, link);

  /// Squares on a side.
  final int size;
  final List<bool> _dark;

  bool isDark(int row, int column) =>
      row < size && column < size && _dark[row * size + column];
}

/// [grid] in black on what is behind it.
class QrGridPainter extends CustomPainter {
  const QrGridPainter(this.grid);

  final QrGrid grid;

  /// Neighbours overlap by this much, so no light seam shows between them.
  static const _overlap = 0.5;

  @override
  void paint(Canvas canvas, Size size) {
    final n = grid.size;
    // On half pixels, the rest left around the code.
    final square = (size.shortestSide / n * 2).roundToDouble() / 2;
    final inset = (size.shortestSide - square * n) / 2;
    final ink = Paint()..color = const Color(0xFF000000);
    for (var row = 0; row < n; row++) {
      for (var column = 0; column < n; column++) {
        if (!grid.isDark(row, column)) continue;
        final from = column;
        final below = grid.isDark(row + 1, column);
        // One rectangle for the squares beside each other that end alike.
        while (grid.isDark(row, column + 1) &&
            grid.isDark(row + 1, column + 1) == below) {
          column++;
        }
        canvas.drawRect(
          Rect.fromLTWH(
            inset + from * square,
            inset + row * square,
            (column + 1 - from) * square +
                (grid.isDark(row, column + 1) ? _overlap : 0),
            square + (below ? _overlap : 0),
          ),
          ink,
        );
      }
    }
  }

  @override
  bool shouldRepaint(QrGridPainter oldDelegate) => grid != oldDelegate.grid;
}
