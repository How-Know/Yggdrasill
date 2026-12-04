import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:ygg_arithmetic/ygg_arithmetic.dart' show ArithmeticOp;

/// 표지 전체와 기호에 같은 정사각 격자 좌표를 쓴다.
class AdditionTrainingCover extends StatelessWidget {
  const AdditionTrainingCover({super.key, this.operation = ArithmeticOp.add});
  final ArithmeticOp operation;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _AdditionCoverPainter(operation),
        child: const SizedBox.expand(),
      );
}

class _AdditionCoverPainter extends CustomPainter {
  const _AdditionCoverPainter(this.operation);
  final ArithmeticOp operation;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.shortestSide / 4;
    if (unit <= 0) return;
    canvas.drawColor(const Color(0xFFFAF6EA), BlendMode.srcOver);
    final grid = Paint()
      ..color = const Color(0x246D806F)
      ..strokeWidth = 0.75;
    for (var x = unit; x < size.width; x += unit) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (var y = unit; y < size.height; y += unit) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final cross = Offset(size.width - unit, unit);
    final ink = Paint();
    final horizontal =
        Rect.fromCenter(center: cross, width: 2 * unit, height: unit / 4);
    final vertical =
        Rect.fromCenter(center: cross, width: unit / 4, height: 2 * unit);
    if (operation == ArithmeticOp.mul || operation == ArithmeticOp.integerMul || operation == ArithmeticOp.rationalMul) {
      canvas.save();
      canvas.translate(cross.dx, cross.dy);
      canvas.rotate(math.pi / 4);
      canvas.translate(-cross.dx, -cross.dy);
    }
    canvas.drawRect(horizontal, ink..color = const Color(0xFF234342));
    if (operation == ArithmeticOp.div || operation == ArithmeticOp.integerDiv || operation == ArithmeticOp.rationalDiv) {
      ink.color = const Color(0xFF72895C);
      for (final sign in [-1, 1]) {
        canvas.drawCircle(
            cross + Offset(0, sign * unit * .56), unit * .17, ink);
      }
      return;
    }
    if (operation == ArithmeticOp.sub || operation == ArithmeticOp.integerSub || operation == ArithmeticOp.rationalSub) return;
    canvas.drawRect(vertical, ink..color = const Color(0xFF72895C));
    canvas.drawRect(
        horizontal.intersect(vertical), ink..color = const Color(0xFF293F32));
    if (operation == ArithmeticOp.mul || operation == ArithmeticOp.integerMul || operation == ArithmeticOp.rationalMul) canvas.restore();
  }

  @override
  bool shouldRepaint(_AdditionCoverPainter oldDelegate) =>
      oldDelegate.operation != operation;
}
