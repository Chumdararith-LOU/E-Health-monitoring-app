import 'package:flutter/material.dart';

import '../theme/icons.dart';
import '../theme/tokens.dart';
import 'app_text.dart';
import 'pickers.dart';

/// The small "!" next to a screen or a card. Tapping it opens the explanation, so the screen
/// itself stays free of paragraphs.
class InfoButton extends StatelessWidget {
  const InfoButton({super.key, required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: title,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => showSheet<void>(context, title: title, builder: (_) => AppText(body)),
        child: const SizedBox(
          width: Touch.compact,
          height: Touch.compact,
          child: Icon(Mdi.informationOutline, size: 24, color: C.textMuted),
        ),
      ),
    );
  }
}
