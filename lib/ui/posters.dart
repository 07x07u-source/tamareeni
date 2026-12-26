import 'package:flutter/material.dart';

import '../features/video/machine_media.dart';
import '../data/ppl_catalog.dart';

const posterIds = {
  'leg_press',
  'leg_curl',
  'leg_extension',
  'glute_bridge',
  'chest_press',
  'incline_machine',
  'pec_deck',
  'pushdown',
  'crunch',
  'lat_pulldown',
  'row',
  'hammer',
  'wrist_flex',
  'wrist_extend',
  'shoulder_press',
  'lateral_raise',
  'reverse_pec',
  'dead_bug',
  'incline_db',
  'flat_db',
  'front_plank',
};

class ExercisePoster extends StatelessWidget {
  final String id;
  final BoxFit fit;
  const ExercisePoster(this.id, {super.key, this.fit = BoxFit.contain});
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xFFF2F3F0),
    child: posterIds.contains(id) || machinePhotoIds.contains(id)
        ? Image.asset(
            'assets/posters/${id}_0.jpg',
            fit: fit,
            cacheWidth: 640,
            errorBuilder: (c, e, s) => const Center(
              child: Icon(
                Icons.fitness_center,
                size: 38,
                color: Color(0xFF44544B),
              ),
            ),
          )
        : pplClips.containsKey(id)
        ? CustomPaint(
            painter: _EquipmentSketch(id),
            child: const SizedBox.expand(),
          )
        : Center(
            child: Icon(
              id == 'side_plank'
                  ? Icons.accessibility_new
                  : Icons.directions_walk,
              size: 44,
              color: const Color(0xFF44544B),
            ),
          ),
  );
}

// Small original, schematic equipment views used when a local photo is absent.
class _EquipmentSketch extends CustomPainter {
  final String id;
  const _EquipmentSketch(this.id);
  @override
  bool shouldRepaint(_EquipmentSketch oldDelegate) => id != oldDelegate.id;
  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / 112;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(scale);
    canvas.translate(-56, -56);
    const ink = Color(0xff25443e),
        accent = Color(0xff138265),
        light = Color(0xff92b7ac);
    void line(
      double x,
      double y,
      double a,
      double b, [
      double w = 5,
      Color color = ink,
    ]) => canvas.drawLine(
      Offset(x, y),
      Offset(a, b),
      Paint()
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
    void disc(double x, double y, double radius, Color color) =>
        canvas.drawCircle(Offset(x, y), radius, Paint()..color = color);
    void wheel(double x, double y) {
      disc(x, y, 6, ink);
      disc(x, y, 3, light);
    }

    void tower(double x) {
      line(x, 90, x, 19);
      line(x - 9, 91, x + 10, 91);
      wheel(x, 20);
      for (var i = 0; i < 5; i++) {
        line(x - 7, 84 - i * 6, x + 7, 84 - i * 6, 4, i == 2 ? accent : ink);
      }
    }

    void bench(bool raised) {
      line(30, 90, 34, 68);
      line(80, 90, 76, 68);
      line(29, 68, 83, 68, 9, accent);
      if (raised) {
        line(44, 65, 26, 29, 10, accent);
      }
    }

    void bar(double y) {
      line(12, y, 100, y, 4);
      for (final x in [23.0, 89.0]) {
        line(x, y - 14, x, y + 14, 8, accent);
      }
    }

    line(10, 96, 102, 96, 3, const Color(0xffcbdad5));
    if (id.contains('smith')) {
      for (final x in [33.0, 79.0]) {
        line(x, 90, x, 15, 4);
        line(x - 7, 91, x + 8, 91);
      }
      line(33, 15, 79, 15);
      bar(39);
      bench(!id.startsWith('smith'));
    } else if (id.contains('dumbbell') || id.contains('barbell')) {
      final seated =
          id.startsWith('seated') ||
          id.contains('incline') ||
          id.contains('lying') ||
          id.contains('flat') ||
          id.endsWith('_row') ||
          id.endsWith('_thrust');
      if (seated) {
        bench(id.startsWith('incline') || id.startsWith('seated'));
      }
      if (id.contains('barbell')) {
        bar(52);
        bench(false);
      } else {
        canvas.save();
        canvas.translate(60, seated ? 35 : 54);
        canvas.rotate(-.35);
        line(-34, 0, 34, 0, 7);
        for (final k in [-1.0, 1.0]) {
          line(21 * k, -16, 21 * k, 16, 10, accent);
          line(31 * k, -10, 31 * k, 10, 7);
        }
        canvas.restore();
      }
    } else if (id.contains('cable') || id.contains('pulldown')) {
      tower(23);
      final high =
          id.contains('crunch') ||
          id.contains('pushdown') ||
          id.contains('pulldown') ||
          id.contains('face_pull') ||
          id.contains('fly');
      final y = high ? 20.0 : 86.0;
      line(23, y, 64, y, 3);
      wheel(64, y);
      final grip = high ? 42.0 : 58.0;
      line(64, y, 64, grip, 2);
      line(50, grip, 78, grip, 5, accent);
      if (id.contains('fly')) {
        tower(90);
      }
      if (id.contains('pulldown')) {
        line(63, 91, 63, 72);
        line(50, 70, 76, 70, 9, accent);
      }
    } else if (id.contains('hack_squat') || id.contains('leg_press')) {
      line(12, 91, 100, 91);
      line(30, 88, 87, 16, 6);
      line(86, 21, 95, 91);
      line(34, 76, 65, 37, 11, accent);
      line(54, 19, 80, 40, 7);
      disc(60, 52, 12, ink);
      disc(60, 52, 5, light);
      line(12, 69, 32, 88, 7);
    } else if (id.contains('pull_up') || id.contains('chair')) {
      tower(28);
      line(28, 18, 80, 18);
      line(79, 18, 88, 26, 6, accent);
      line(46, 89, 46, 31);
      line(45, 54, 84, 54, 7, accent);
      line(82, 54, 82, 42);
      line(42, 90, 90, 90);
      if (id.contains('pull_up')) {
        line(46, 73, 77, 73, 8, accent);
      }
    } else if (id.contains('machine')) {
      tower(88);
      bench(true);
      if (id.contains('thrust')) {
        line(55, 82, 82, 55);
        line(56, 54, 82, 55, 9);
      } else if (id.contains('lateral')) {
        line(47, 43, 73, 30);
        line(71, 28, 75, 42, 8, accent);
      } else {
        line(71, 65, 60, 41, 8, accent);
        line(66, 37, 85, 37);
        line(66, 30, 66, 45, 5);
      }
    } else if (id.contains('band')) {
      line(23, 18, 23, 91, 6);
      line(23, 48, 86, 29, 4, accent);
      line(23, 48, 86, 65, 4, accent);
      line(86, 23, 86, 35);
      line(86, 59, 86, 71);
    } else {
      line(14, 89, 96, 89, 7, accent);
      if (id.contains('ball')) {
        disc(48, 53, 32, light);
        disc(48, 53, 27, accent);
        disc(36, 39, 5, light);
      } else if (id.contains('wall')) {
        line(18, 15, 18, 86);
        disc(42, 27, 8, ink);
        line(18, 39, 46, 39);
        line(46, 39, 74, 84, 8);
      } else {
        final kneel = id.contains('kneeling'), side = id.contains('side_plank');
        final y = side || kneel ? 49.0 : 65.0;
        disc(20, y - 8, 8, ink);
        line(31, y, 58, y + 5, 9);
        line(31, y, 27, 82);
        line(13, 82, 27, 82);
        if (side) {
          line(35, y, 35, 18, 5, accent);
        }
        line(
          58,
          y + 5,
          78,
          kneel
              ? 82
              : side
              ? 70
              : 42,
          7,
        );
        line(
          78,
          kneel
              ? 82
              : side
              ? 70
              : 42,
          96,
          kneel
              ? 69
              : side
              ? 83
              : 60,
          6,
        );
      }
    }
    canvas.restore();
  }
}
