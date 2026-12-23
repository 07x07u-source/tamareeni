import 'package:flutter/material.dart';

import '../features/video/machine_media.dart';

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
