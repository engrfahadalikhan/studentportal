import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/app_palettes.dart';
import '../theme/theme_controller.dart';
import 'menu_wheel.dart';

/// A glassmorphism home menu: the same [WheelItem] list rendered as frosted
/// glass cards floating over a soft ink→green backdrop with gold light blooms.
/// Drop-in sibling of [MenuWheel]/[IconCloud3D] — fills the height it is given
/// and just TAP a card to open it.
class GlassMenu extends StatelessWidget {
  const GlassMenu({super.key, required this.items});

  final List<WheelItem> items;

  AppPalette get _pal => ThemeController.instance.palette;

  @override
  Widget build(BuildContext context) {
    final pal = _pal;
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Stack(
        children: [
          // Backdrop: the app's ink→green hero gradient so the frosting has
          // something rich to blur.
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [pal.heroFrom, pal.heroTo],
                ),
              ),
            ),
          ),
          // Two soft gold/green light blooms behind the glass.
          Positioned(
            top: -40,
            right: -30,
            child: _bloom(pal.secondary.withValues(alpha: 0.55), 200),
          ),
          Positioned(
            bottom: -50,
            left: -40,
            child: _bloom(pal.primary.withValues(alpha: 0.40), 220),
          ),
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
              child: GridView.builder(
                physics: const BouncingScrollPhysics(),
                gridDelegate:
                    const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.12,
                ),
                itemCount: items.length,
                itemBuilder: (context, i) => _GlassCard(
                  item: items[i],
                  gold: pal.secondary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bloom(Color color, double size) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color, color.withValues(alpha: 0)],
          ),
        ),
      ),
    );
  }
}

class _GlassCard extends StatelessWidget {
  const _GlassCard({required this.item, required this.gold});

  final WheelItem item;
  final Color gold;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.28),
              width: 1,
            ),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              splashColor: gold.withValues(alpha: 0.25),
              highlightColor: Colors.white.withValues(alpha: 0.08),
              onTap: item.onTap,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: gold.withValues(alpha: 0.22),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: gold.withValues(alpha: 0.6),
                          width: 1,
                        ),
                      ),
                      child: Icon(item.icon, color: gold, size: 22),
                    ),
                    const Spacer(),
                    Text(
                      item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 14.5,
                      ),
                    ),
                    if (item.sub.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        item.sub,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.72),
                          fontSize: 11.5,
                          height: 1.15,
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
    );
  }
}
