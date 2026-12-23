import 'package:flutter/material.dart';

const editorialRecipes = {
  'breakfast',
  'home_shake',
  'lunch',
  'fruit_snack',
  'dinner',
  'lunch_pasta',
  'lunch_beef',
  'dinner_chickpeas',
};
String? recipePhoto(Map snapshot) {
  final id = (snapshot['id'] as String? ?? '').replaceFirst('n_recipe_', '');
  return editorialRecipes.contains(id) &&
          (snapshot['recipeVersion'] ?? snapshot['version']) == 1
      ? id
      : null;
}

/// Local generated editorial imagery. Text and controls remain native and scalable.
class EditorialPhoto extends StatelessWidget {
  final String name;
  final double? height, width;
  final double radius;
  final String? semanticLabel;
  const EditorialPhoto(
    this.name, {
    super.key,
    this.height,
    this.width,
    this.radius = 24,
    this.semanticLabel,
  });
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: Image.asset(
      'assets/editorial/$name-v1.jpg',
      height: height,
      width: width,
      fit: BoxFit.cover,
      excludeFromSemantics: semanticLabel == null,
      semanticLabel: semanticLabel,
      filterQuality: FilterQuality.medium,
      cacheWidth: width != null && width! < 150 ? 300 : 1200,
      frameBuilder: (c, child, frame, synchronous) => synchronous
          ? child
          : AnimatedOpacity(
              opacity: frame == null ? 0 : 1,
              duration: MediaQuery.disableAnimationsOf(c)
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              child: child,
            ),
      errorBuilder: (c, e, s) => SizedBox(
        height: height,
        width: width,
        child: ColoredBox(
          color: Theme.of(c).colorScheme.surfaceContainerHighest,
          child: const Center(child: Icon(Icons.photo_outlined)),
        ),
      ),
    ),
  );
}

class EditorialBanner extends StatelessWidget {
  final String name;
  final String? caption;
  final double height;
  const EditorialBanner(
    this.name, {
    super.key,
    this.caption,
    this.height = 148,
  });
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: double.infinity,
        child: EditorialPhoto(name, height: height),
      ),
      if (caption != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(caption!, style: Theme.of(context).textTheme.bodySmall),
        ),
    ],
  );
}
