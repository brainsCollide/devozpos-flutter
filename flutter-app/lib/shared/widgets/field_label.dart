import 'package:material_ui/material_ui.dart';

import 'package:devoz_pos/shared/theme/devoz_theme.dart';

/// Label placed above a text field (fields keep their hints inside).
class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: context.text.labelMedium?.copyWith(
          color: DevozPalette.ink,
          fontWeight: FontWeight.w600,
          fontSize: 13.5,
        ),
      ),
    );
  }
}
