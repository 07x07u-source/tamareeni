import 'package:flutter/material.dart';

import 'common.dart';

/// Original vector guide for this exact variant: two feet, one dumbbell, one
/// hand on a fixed support. It does not reuse the unsupported two-dumbbell photo.
class SupportedCalfGuide extends StatelessWidget {
  const SupportedCalfGuide({super.key});
  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'النسخة مع دعامة ودامبل واحد',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        for (final raised in [false, true]) ...[
          AspectRatio(
            aspectRatio: 4 / 3,
            child: Semantics(
              label: raised
                  ? 'ارفع الكعبين معًا واليد ثابتة على الدعامة والدامبل بجانب الجسم'
                  : 'قف على القدمين معًا، يد على دعامة ثابتة ودامبل واحد في اليد الأخرى',
              child: CustomPaint(painter: _CalfPainter(raised)),
            ),
          ),
          Text(
            raised
                ? 'ارفع الكعبين ثم اخفض بتحكم'
                : 'القدمين على الأرض · يد للتوازن ويد تحمل الدامبل',
          ),
        ],
        const SizedBox(height: 8),
        const Text(
          'رسم مبسط أصلي لنسختك، وليس فيديو. لا تعتمد على الدعامة لرفع جسمك. أدخل وزن الدامبل المضاف وحده.',
        ),
      ],
    ),
  );
}

class _CalfPainter extends CustomPainter {
  final bool raised;
  const _CalfPainter(this.raised);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFFF2F3F0),
    );
    Offset point(double x, double y) => Offset(x * size.width, y * size.height);
    final lift = raised ? 0.045 : 0.0;
    void line(
      double x,
      double y,
      double x2,
      double y2,
      Color color,
      double width,
    ) {
      canvas.drawLine(
        point(x, y),
        point(x2, y2),
        Paint()
          ..color = color
          ..strokeWidth = size.width * width
          ..strokeCap = StrokeCap.round,
      );
    }

    const grey = Color(0xFF596B60),
        dark = Color(0xFF26382D),
        orange = Color(0xFFE47743);
    line(.1, .94, .88, .94, const Color(0xFFB3BFB7), .008);
    line(.17, .35, .17, .93, dark, .018);
    line(.12, .35, .25, .35, dark, .018);
    line(.1, .93, .26, .93, dark, .018);
    canvas.drawCircle(
      point(.5, .15 - lift),
      size.width * .052,
      Paint()..color = grey,
    );
    line(.5, .23 - lift, .5, .50 - lift, grey, .10);
    line(.43, .27 - lift, .31, .40 - lift, grey, .036);
    line(.31, .40 - lift, .18, .35, grey, .031);
    line(.57, .27 - lift, .64, .43 - lift, grey, .036);
    line(.64, .43 - lift, .64, .57 - lift, grey, .031);
    line(.60, .59 - lift, .70, .59 - lift, dark, .014);
    line(.60, .565 - lift, .60, .615 - lift, dark, .032);
    line(.70, .565 - lift, .70, .615 - lift, dark, .032);
    for (final x in [.45, .56]) {
      final ankle = x - .01;
      line(x, .50 - lift, x, .69 - lift, grey, .055);
      line(x, .70 - lift, ankle, .87 - lift, orange, .039);
      line(ankle, .87 - lift, x - .018, .92 - (raised ? 0.055 : 0), grey, .024);
      line(x - .018, .92 - (raised ? 0.055 : 0), x + .055, .92, grey, .024);
    }
    if (raised) {
      line(.84, .88, .84, .72, orange, .012);
      line(.84, .72, .81, .76, orange, .012);
      line(.84, .72, .87, .76, orange, .012);
    }
  }

  @override
  bool shouldRepaint(covariant _CalfPainter oldDelegate) =>
      oldDelegate.raised != raised;
}
