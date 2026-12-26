import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_easy/liquid_glass_easy.dart';

export 'package:liquid_glass_easy/liquid_glass_easy.dart';

LiquidGlassStyle appGlass(
  BuildContext context, {
  Color? tint,
  double radius = 24,
}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return LiquidGlassStyle(
    shape: LiquidGlassShape.continuousRoundedRectangle(cornerRadius: radius),
    color: MediaQuery.highContrastOf(context)
        ? (tint ?? Theme.of(context).colorScheme.surface).withValues(alpha: 1)
        : tint ?? (dark ? const Color(0xA52A302F) : const Color(0xB5FFFFFF)),
    blur: 0,
    refractionIndex: MediaQuery.highContrastOf(context) ? 1 : 1.10,
    refractionWidth: 12,
    dispersion: 0,
    specular: const LiquidGlassLight.specular(
      thickness: 1.4,
      intensity: .55,
      oppositeIntensity: .2,
    ),
    shadow: const LiquidGlassShadow(blur: 6, opacity: .10),
    // Repeated content controls use frost; the floating dock owns refraction.
    liteGlass: true,
  );
}

class GlassShell extends StatelessWidget {
  final Widget child;
  final int index;
  final ValueChanged<int> onSelected;
  final bool preventExit;
  final bool externalNavigation;
  const GlassShell({
    super.key,
    required this.child,
    required this.index,
    required this.onSelected,
    this.preventExit = false,
    this.externalNavigation = false,
  });
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: index == 0 && !preventExit,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop && index != 0) onSelected(0);
    },
    child: Scaffold(
      extendBody: true,
      resizeToAvoidBottomInset: true,
      body: child,
      bottomNavigationBar: externalNavigation
          ? null
          : MediaQuery.viewInsetsOf(context).bottom > 0
          ? const SizedBox.shrink()
          : TamareeniNav(index: index, onSelected: onSelected),
    ),
  );
}

const navigationIds = ['home', 'plans', 'nutrition', 'progress', 'profile'];
const navigationLabels = [
  'الرئيسية',
  'التمارين',
  'التغذية',
  'التقدم',
  'المزيد',
];

class TamareeniNav extends StatelessWidget {
  final int index;
  final ValueChanged<int> onSelected;
  const TamareeniNav({
    super.key,
    required this.index,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final large = MediaQuery.textScalerOf(context).scale(12) > 17;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final contrast = MediaQuery.highContrastOf(context);
    final height = large ? 80.0 : 70.0;
    final duration = reduced
        ? Duration.zero
        : const Duration(milliseconds: 360);
    final indicator = LiquidGlassStyle(
      shape: LiquidGlassShape.continuousRoundedRectangle(cornerRadius: 100),
      color: contrast
          ? colors.surfaceContainerHighest
          : dark
          ? const Color(0x20FFFFFF)
          : const Color(0x0D000000),
      blur: 0,
      specular: const LiquidGlassLight.specular(
        thickness: .7,
        intensity: .5,
        oppositeIntensity: .15,
      ),
      liteGlass: true,
    );
    void select(int i) {
      if (i != index && !reduced) HapticFeedback.selectionClick();
      onSelected(i);
    }

    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(12, 6, 12, 4),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: SizedBox(
            height: height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                IgnorePointer(
                  child: LiquidGlassLens(
                    style: LiquidGlassStyle(
                      shape: LiquidGlassShape.continuousRoundedRectangle(
                        cornerRadius: 100,
                      ),
                      color: contrast
                          ? colors.surfaceContainer
                          : dark
                          ? const Color(0x90303136)
                          : const Color(0x9CFFFFFF),
                      blur: 3.5,
                      refractionIndex: 1.13,
                      refractionWidth: 14,
                      specular: const LiquidGlassLight.specular(
                        thickness: 1.3,
                        intensity: 1.2,
                        oppositeIntensity: .35,
                      ),
                      glow: const LiquidGlassLight.glow(
                        thickness: 3,
                        intensity: .15,
                      ),
                      shadow: const LiquidGlassShadow(blur: 12, opacity: .12),
                      liteGlass:
                          reduced ||
                          contrast ||
                          Theme.of(context).platform == TargetPlatform.iOS,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(6),
                  child: LayoutBuilder(
                    builder: (c, box) {
                      // One capsule, five fixed equal hit regions; the decorative lens
                      // moves independently and can never move or steal a tap target.
                      final cell = box.maxWidth / 5;
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          IgnorePointer(
                            child: TweenAnimationBuilder<double>(
                              tween: Tween(
                                begin: index.toDouble(),
                                end: index.toDouble(),
                              ),
                              duration: duration,
                              curve: Curves.easeOutCubic,
                              builder: (c, value, _) {
                                final center = Offset(
                                  box.maxWidth - (value + .5) * cell,
                                  box.maxHeight / 2,
                                );
                                if (reduced || contrast) {
                                  return Stack(
                                    children: [
                                      Positioned(
                                        left: center.dx - cell / 2,
                                        top: 0,
                                        bottom: 0,
                                        width: cell,
                                        child: LiquidGlassLens(
                                          key: const ValueKey(
                                            'nav-selection-glass',
                                          ),
                                          style: indicator,
                                        ),
                                      ),
                                    ],
                                  );
                                }
                                return LiquidGlassMotionPill(
                                  key: const ValueKey('nav-selection-glass'),
                                  center: center,
                                  active: (value - index).abs() > .005,
                                  restSize: Size(cell, box.maxHeight),
                                  activeSize: Size(cell + 3, box.maxHeight - 2),
                                  style: indicator,
                                  motion: const LiquidGlassLensMotionSpec(
                                    maxDeformation: .075,
                                    sensitivity: .000025,
                                    responseTime: .14,
                                  ),
                                );
                              },
                            ),
                          ),
                          Row(
                            textDirection: TextDirection.rtl,
                            children: List.generate(5, (i) {
                              final selected = i == index;
                              final ink = selected
                                  ? colors.primary
                                  : colors.onSurface;
                              return Expanded(
                                child: Semantics(
                                  container: true,
                                  button: true,
                                  selected: selected,
                                  label: navigationLabels[i],
                                  onTap: () => select(i),
                                  child: ExcludeSemantics(
                                    child: Tooltip(
                                      message: navigationLabels[i],
                                      child: Material(
                                        color: Colors.transparent,
                                        child: InkWell(
                                          key: ValueKey(
                                            'nav-${navigationIds[i]}',
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            100,
                                          ),
                                          onTap: () => select(i),
                                          child: SizedBox.expand(
                                            child: Column(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                AnimatedScale(
                                                  scale: selected ? 1.04 : 1,
                                                  duration: duration,
                                                  child: Icon(
                                                    const [
                                                      Icons.home_rounded,
                                                      Icons.grid_view_rounded,
                                                      Icons.restaurant_rounded,
                                                      Icons.insights_rounded,
                                                      Icons.person_rounded,
                                                    ][i],
                                                    size: 23,
                                                    color: ink,
                                                  ),
                                                ),
                                                if (!large || selected) ...[
                                                  const SizedBox(height: 3),
                                                  Padding(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 2,
                                                        ),
                                                    child: FittedBox(
                                                      fit: BoxFit.scaleDown,
                                                      child: Text(
                                                        navigationLabels[i],
                                                        maxLines: 1,
                                                        style: TextStyle(
                                                          fontSize: 11,
                                                          height: 1.3,
                                                          fontWeight: selected
                                                              ? FontWeight.w700
                                                              : FontWeight.w500,
                                                          color: ink,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class GlassAction extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool busy;
  const GlassAction({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.busy = false,
  });
  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (c, box) => LiquidGlassButton(
        width: box.hasBoundedWidth ? box.maxWidth : null,
        height: 54 + (scale - 1).clamp(0, 1.5) * 48,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        onPressed: busy ? null : onPressed,
        foregroundColor: colors.onPrimary,
        style: appGlass(
          context,
          tint: colors.primary.withValues(alpha: .94),
          radius: 26,
        ),
        touch: MediaQuery.disableAnimationsOf(context)
            ? null
            : const LiquidGlassTouch(flex: LiquidGlassFlex.subtle()),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy)
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.onPrimary,
                ),
              ),
            if (!busy && icon != null && box.maxWidth > 190)
              Icon(icon, size: 22),
            if (busy || (icon != null && box.maxWidth > 190))
              const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                maxLines: 2,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                  height: 1.3,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class GlassControl extends StatelessWidget {
  final IconData? icon;
  final String? label;
  final String tooltip;
  final VoidCallback? onTap;
  final bool selected;
  const GlassControl({
    super.key,
    this.icon,
    this.label,
    required this.tooltip,
    this.onTap,
    this.selected = false,
  });
  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: LiquidGlassButton(
      width: 50,
      height: 48,
      onPressed: onTap,
      style: appGlass(
        context,
        tint: selected
            ? Theme.of(context).colorScheme.primary.withValues(alpha: .14)
            : Theme.of(context).colorScheme.surfaceContainerHighest
                  .withValues(alpha: .75),
        radius: 22,
      ),
      foregroundColor: selected
          ? Theme.of(context).colorScheme.primary
          : Theme.of(context).colorScheme.onSurface,
      padding: EdgeInsets.zero,
      touch: MediaQuery.disableAnimationsOf(context)
          ? null
          : const LiquidGlassTouch(flex: LiquidGlassFlex.subtle()),
      child: Center(
        child: icon != null
            ? Icon(icon, size: 24)
            : FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label ?? '',
                  maxLines: 1,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
      ),
    ),
  );
}
