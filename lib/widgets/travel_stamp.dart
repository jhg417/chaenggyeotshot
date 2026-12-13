import 'package:flutter/material.dart';

/// Small illustrations used on the app's paper-like entry and empty screens.
enum TravelMotif { coast, suitcase, journal }

const travelInk = Color(0xff173e39);
const travelPaper = Color(0xfffffaf1);
const _apricot = Color(0xfff4a268);
const _pine = Color(0xff316a5c);
const _sage = Color(0xffa6c9ad);
const _gold = Color(0xffffd580);

ThemeData travelFormTheme(BuildContext context) {
  final base = Theme.of(context);
  return base.copyWith(
    colorScheme: base.colorScheme.copyWith(
      primary: travelInk,
      onPrimary: Colors.white,
      primaryContainer: const Color(0xffe1ece2),
      onPrimaryContainer: travelInk,
      secondary: _pine,
      secondaryContainer: const Color(0xffe1ece2),
      onSecondaryContainer: travelInk,
    ),
    inputDecorationTheme: base.inputDecorationTheme.copyWith(errorMaxLines: 6),
    textSelectionTheme: base.textSelectionTheme.copyWith(
      cursorColor: travelInk,
      selectionColor: _sage.withValues(alpha: .55),
      selectionHandleColor: travelInk,
    ),
  );
}

class TravelStamp extends StatelessWidget {
  const TravelStamp(this.motif, {super.key, this.width = 100});
  final TravelMotif motif;
  final double width;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      width: width,
      height: width * .8,
      child: CustomPaint(painter: _StampPainter(motif)),
    ),
  );
}

class TravelFormHeading extends StatelessWidget {
  const TravelFormHeading(this.title, this.motif, {super.key});
  final String title;
  final TravelMotif motif;

  @override
  Widget build(BuildContext context) {
    final compact =
        MediaQuery.viewInsetsOf(context).bottom > 0 ||
        MediaQuery.sizeOf(context).width < 350;
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(color: travelInk, fontWeight: FontWeight.bold),
          ),
        ),
        const SizedBox(width: 8),
        TravelStamp(motif, width: compact ? 38 : 62),
      ],
    );
  }
}

class _StampPainter extends CustomPainter {
  const _StampPainter(this.motif);
  final TravelMotif motif;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 140, size.height / 112);
    final paint = Paint();
    void box(double x, double y, double w, double h, double r, Color c) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)),
        paint..color = c,
      );
    }

    void disc(double x, double y, double r, Color c) =>
        canvas.drawCircle(Offset(x, y), r, paint..color = c);
    void line(
      double x,
      double y,
      double ex,
      double ey,
      Color c,
      double width,
    ) => canvas.drawLine(
      Offset(x, y),
      Offset(ex, ey),
      paint
        ..color = c
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round,
    );
    void fill(Path path, Color c) => canvas.drawPath(path, paint..color = c);

    // Punched edges reveal the actual background of each screen.
    final holes = Path();
    for (var x = 8; x < 140; x += 12) {
      for (final y in [2, 110]) {
        holes.addOval(
          Rect.fromCircle(
            center: Offset(x.toDouble(), y.toDouble()),
            radius: 3,
          ),
        );
      }
    }
    for (var y = 10; y < 110; y += 12) {
      for (final x in [2, 138]) {
        holes.addOval(
          Rect.fromCircle(
            center: Offset(x.toDouble(), y.toDouble()),
            radius: 3,
          ),
        );
      }
    }
    final paper = Path()..addRect(const Rect.fromLTWH(2, 2, 136, 108));
    final edge = Path.combine(PathOperation.difference, paper, holes);
    canvas.drawShadow(edge, travelInk.withValues(alpha: .28), 2, false);
    fill(edge, const Color(0xfffff1d8));
    canvas.save();
    canvas.clipRect(const Rect.fromLTWH(11, 11, 118, 90));
    box(11, 11, 118, 90, 0, switch (motif) {
      TravelMotif.coast => const Color(0xfff3ba8b),
      TravelMotif.suitcase => const Color(0xffead594),
      TravelMotif.journal => const Color(0xffd1d8cb),
    });
    switch (motif) {
      case TravelMotif.coast:
        disc(95, 34, 15, _gold);
        fill(
          Path()
            ..moveTo(9, 68)
            ..lineTo(41, 34)
            ..lineTo(71, 63)
            ..lineTo(86, 53)
            ..lineTo(131, 74)
            ..lineTo(131, 101)
            ..lineTo(9, 101)
            ..close(),
          _sage,
        );
        fill(
          Path()
            ..moveTo(9, 75)
            ..lineTo(32, 64)
            ..lineTo(54, 45)
            ..lineTo(88, 76)
            ..lineTo(131, 70)
            ..lineTo(131, 101)
            ..lineTo(9, 101)
            ..close(),
          _pine,
        );
        fill(
          Path()
            ..moveTo(9, 83)
            ..quadraticBezierTo(46, 71, 75, 79)
            ..quadraticBezierTo(95, 84, 131, 72)
            ..lineTo(131, 101)
            ..lineTo(9, 101)
            ..close(),
          travelInk,
        );
        fill(
          Path()
            ..moveTo(78, 76)
            ..quadraticBezierTo(117, 79, 82, 86)
            ..quadraticBezierTo(49, 94, 74, 102)
            ..lineTo(96, 102)
            ..quadraticBezierTo(63, 93, 95, 86)
            ..quadraticBezierTo(120, 78, 78, 76)
            ..close(),
          const Color(0xffefd4a6),
        );
      case TravelMotif.suitcase:
        canvas.translate(70, 57);
        canvas.rotate(-.12);
        canvas.translate(-70, -57);
        box(56, 23, 27, 19, 5, travelInk);
        box(60, 27, 19, 15, 3, _gold);
        box(32, 38, 78, 49, 9, travelInk);
        box(30, 34, 78, 49, 8, _pine);
        box(43, 34, 7, 49, 2, _apricot);
        box(87, 34, 7, 49, 2, _apricot);
        box(43, 52, 7, 5, 1, _gold);
        box(87, 52, 7, 5, 1, _gold);
        disc(71, 58, 10, travelPaper);
        disc(71, 58, 7, _apricot);
        line(66, 62, 73, 55, travelInk, 2);
        line(73, 55, 76, 59, travelInk, 2);
      case TravelMotif.journal:
        canvas.translate(70, 57);
        canvas.rotate(.12);
        canvas.translate(-70, -57);
        box(43, 23, 60, 66, 4, _pine);
        box(40, 20, 60, 66, 4, travelInk);
        box(46, 23, 51, 59, 2, travelPaper);
        box(42, 23, 6, 59, 1, _apricot);
        box(54, 30, 35, 23, 1, _sage);
        disc(78, 37, 4, _gold);
        fill(
          Path()
            ..moveTo(54, 53)
            ..lineTo(66, 38)
            ..lineTo(80, 53)
            ..close(),
          _pine,
        );
        line(55, 62, 84, 62, travelInk, 2);
        line(55, 69, 74, 69, travelInk, 2);
        fill(
          Path()
            ..moveTo(82, 20)
            ..lineTo(90, 20)
            ..lineTo(90, 40)
            ..lineTo(86, 36)
            ..lineTo(82, 40)
            ..close(),
          _apricot,
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StampPainter oldDelegate) => oldDelegate.motif != motif;
}
