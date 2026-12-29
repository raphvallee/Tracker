import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:forui/forui.dart';

/// What is on the screen of the keyboard now.
typedef _Look = ({double rise, bool digits, String action, bool dark});

/// Stands in for the phone's keyboard in a capture. The system draws the real
/// one, so a widget test has neither its picture nor the room it takes.
///
/// It follows the focused field: up on a phone-sized screen while the field
/// asks for a keyboard, and not for one the app's own keypad types in. It says
/// that it is simulated, so nobody takes it for a capture of a phone.
///
/// Painted, not built from widgets: a scenario's `find.text` never meets a key.
class SimulatedKeyboard {
  SimulatedKeyboard(this._tester, {required this.isDark});

  final WidgetTester _tester;
  final bool Function() isDark;

  final ValueNotifier<_Look> _look = ValueNotifier((
    rise: 0,
    digits: false,
    action: 'return',
    dark: false,
  ));

  Size get _screen => _tester.view.physicalSize / _tester.view.devicePixelRatio;

  /// Goes to where the keyboard comes to rest. Whether anything changed.
  bool jump() => _follow(1);

  /// [step] of its way there: fast first, about a quarter of a second in all.
  void move(Duration step) => _follow(1 - math.exp(-step.inMilliseconds / 45));

  bool _follow(double share) {
    final input = _tester.testTextInput;
    final args = input.setClientArgs;
    final type = (args?['inputType'] as Map?)?['name'];
    final up =
        _screen.width < 600 &&
        input.isVisible &&
        input.hasAnyClients &&
        type != 'TextInputType.none';
    final was = _look.value;
    // On its way down it keeps the keys it had.
    final digits = up
        ? type == 'TextInputType.number' || type == 'TextInputType.phone'
        : was.digits;
    final to = up ? _heightOf(digits, _screen.width) : 0.0;
    final rise = was.rise + (to - was.rise) * share;
    final now = (
      rise: (to - rise).abs() < 1 ? to : rise,
      digits: digits,
      action: up ? _actionOf('${args?['inputAction']}') : was.action,
      dark: isDark(),
    );
    if (now == was) return false;
    _look.value = now;
    _tester.view.viewInsets = FakeViewPadding(
      bottom: now.rise * _tester.view.devicePixelRatio,
    );
    return true;
  }

  static String _actionOf(String inputAction) => switch (inputAction
      .split('.')
      .last) {
    final action && ('done' || 'next' || 'search' || 'go' || 'send') => action,
    _ => 'return',
  };

  /// [app] with the keyboard over it, and over its sheets and dialogs. A tap
  /// on the keyboard does not reach what it covers.
  Widget over(Widget app) => Stack(
    textDirection: TextDirection.ltr,
    fit: StackFit.expand,
    children: [
      app,
      ValueListenableBuilder(
        valueListenable: _look,
        builder: (context, look, _) {
          final height = _heightOf(look.digits, _screen.width);
          return Positioned(
            left: 0,
            right: 0,
            bottom: look.rise - height,
            height: height,
            child: AbsorbPointer(child: CustomPaint(painter: _Keys(look))),
          );
        },
      ),
    ],
  );
}

const double _rows = 216;

/// The heights of an iPhone's: the narrow ones have a lower bar over the
/// letters, and digits have none.
double _heightOf(bool digits, double width) => _rows + _barOf(digits, width);

double _barOf(bool digits, double width) => switch (width) {
  _ when digits => 0,
  < 350 => 37,
  _ => 44,
};

class _Keys extends CustomPainter {
  const _Keys(this.look);

  final _Look look;

  static const double _gap = 6;
  static const double _side = 3;
  static const double _keyHeight = 42;
  static const double _rowStep = 54;

  @override
  void paint(Canvas canvas, Size size) {
    final dark = look.dark;
    final ink = dark ? const Color(0xFFFAFAFA) : const Color(0xFF18181B);
    final dim = dark ? const Color(0xFFA1A1A1) : const Color(0xFF71717A);
    final edge = dark ? const Color(0xFF171717) : const Color(0xFFB4B4BB);
    final plain = dark ? const Color(0xFF525252) : const Color(0xFFFFFFFF);
    final special = dark ? const Color(0xFF3A3A3A) : const Color(0xFFC9C9CF);
    final bar = _barOf(look.digits, size.width);

    void write(
      String text,
      Offset center, {
      double size = 20,
      Color? color,
      String family = 'packages/forui/Inter',
    }) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: family,
            fontSize: size,
            color: color ?? ink,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(canvas, center - painter.size.center(Offset.zero));
      painter.dispose();
    }

    void key(
      double x,
      int row,
      double width, {
      String? text,
      IconData? icon,
      bool isSpecial = false,
    }) {
      final rect = Rect.fromLTWH(
        x,
        bar + 6 + row * _rowStep,
        width,
        _keyHeight,
      );
      final shape = RRect.fromRectAndRadius(rect, const Radius.circular(6));
      canvas
        ..drawRRect(shape.shift(const Offset(0, 1)), Paint()..color = edge)
        ..drawRRect(shape, Paint()..color = isSpecial ? special : plain);
      if (text != null) {
        write(text, rect.center, size: text.length > 1 ? 16 : 20);
      }
      if (icon != null) {
        write(
          String.fromCharCode(icon.codePoint),
          rect.center,
          family: 'packages/${icon.fontPackage}/${icon.fontFamily}',
        );
      }
    }

    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = dark ? const Color(0xFF262626) : const Color(0xFFE4E4E7),
    );
    const label = 'Simulated keyboard';
    final inner = size.width - 2 * _side;

    if (look.digits) {
      final width = (inner - 2 * _gap) / 3;
      for (var i = 0; i < 9; i++) {
        key(_side + i % 3 * (width + _gap), i ~/ 3, width, text: '${i + 1}');
      }
      write(
        label,
        Offset(_side + width / 2, 6 + 3 * _rowStep + _keyHeight / 2),
        size: 11,
        color: dim,
      );
      key(_side + width + _gap, 3, width, text: '0');
      key(
        _side + 2 * (width + _gap),
        3,
        width,
        icon: FLucideIcons.delete,
        isSpecial: true,
      );
      return;
    }

    write(label, Offset(size.width / 2, bar / 2 + 3), size: 13, color: dim);
    final width = (inner - 9 * _gap) / 10;
    for (final (row, letters) in const [
      'QWERTYUIOP',
      'ASDFGHJKL',
      'ZXCVBNM',
    ].indexed) {
      final taken = letters.length * (width + _gap) - _gap;
      final start = (size.width - taken) / 2;
      for (var i = 0; i < letters.length; i++) {
        key(start + i * (width + _gap), row, width, text: letters[i]);
      }
    }
    final wide = width * 4 / 3;
    key(_side, 2, wide, icon: FLucideIcons.arrowBigUp, isSpecial: true);
    key(
      size.width - _side - wide,
      2,
      wide,
      icon: FLucideIcons.delete,
      isSpecial: true,
    );
    final end = inner / 4 - _gap;
    key(_side, 3, end, text: '123', isSpecial: true);
    key(_side + end + _gap, 3, inner - 2 * (end + _gap), text: 'space');
    key(size.width - _side - end, 3, end, text: look.action, isSpecial: true);
  }

  @override
  bool shouldRepaint(_Keys old) => old.look != look;
}
