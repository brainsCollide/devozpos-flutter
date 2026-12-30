import 'package:material_ui/material_ui.dart';

import 'package:devoz_pos/shared/theme/devoz_theme.dart';

/// DevOz wordmark: a blue rounded tile with a bold "D", followed by the name.
class DevozMark extends StatelessWidget {
  const DevozMark({super.key, this.size = 36, this.onDark = false, this.showWordmark = true});

  final double size;
  final bool onDark;
  final bool showWordmark;

  @override
  Widget build(BuildContext context) {
    final tile = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: onDark ? Colors.white : DevozPalette.primary,
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Text(
        'D',
        style: TextStyle(
          fontFamily: DevozTheme.headingFont,
          fontSize: size * 0.58,
          height: 1,
          fontWeight: FontWeight.w800,
          color: onDark ? DevozPalette.primary : Colors.white,
        ),
      ),
    );

    if (!showWordmark) return tile;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        tile,
        SizedBox(width: size * 0.32),
        Flexible(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: 'DevOz',
                  style: TextStyle(
                    fontFamily: DevozTheme.headingFont,
                    fontSize: size * 0.56,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.6,
                    color: onDark ? Colors.white : DevozPalette.ink,
                  ),
                ),
                TextSpan(
                  text: ' POS',
                  style: TextStyle(
                    fontFamily: DevozTheme.headingFont,
                    fontSize: size * 0.4,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.4,
                    color: onDark ? const Color(0xFFA9C2FF) : DevozPalette.primary,
                  ),
                ),
              ],
            ),
            maxLines: 1,
            softWrap: false,
          ),
        ),
      ],
    );
  }
}
