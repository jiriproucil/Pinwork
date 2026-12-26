import 'package:flutter/material.dart';

import '../core/l10n.dart';

/// A single, aligned strip matching the dashboard concept.
class WorkflowBanner extends StatelessWidget {
  const WorkflowBanner({super.key});

  static const _steps = [
    ('01 Zachytit', 'Zaznamenejte závadu, úkol nebo nápad.'),
    ('02 Naplánovat', 'Určete další kroky a termín.'),
    ('03 Vyřešit', 'Dotáhněte záznam do úspěšného konce.'),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final muted = dark ? const Color(0xFFBAC7DB) : const Color(0xFF586176);
    final divider = dark ? const Color(0xFF3A506D) : const Color(0xFFD1DDED);
    final intro = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LText(
          'Od záznamu k vyřešení',
          style: TextStyle(
            fontSize: 24,
            height: 1.2,
            fontWeight: FontWeight.w700,
            letterSpacing: -.5,
            color: colors.onSurface,
          ),
        ),
        const SizedBox(height: 12),
        LText(
          'Zachyťte situaci. Přidejte fotky. Mějte přehled.',
          style: TextStyle(fontSize: 15, height: 1.5, color: muted),
        ),
      ],
    );

    Widget step(int index) {
      final (heading, body) = _steps[index];
      final translated = tr(context, heading);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                translated.substring(0, 2),
                style: TextStyle(
                  fontSize: 22,
                  height: 1.25,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.5,
                  color: colors.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  translated.substring(3),
                  style: TextStyle(
                    fontSize: 21,
                    height: 1.3,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -.5,
                    color: colors.onSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LText(
            body,
            style: TextStyle(fontSize: 16, height: 1.5, color: muted),
          ),
        ],
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 26),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF20324B) : const Color(0xFFEEF5FF),
        borderRadius: BorderRadius.circular(12),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          if (box.maxWidth >= 940) {
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 36,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 24),
                      child: intro,
                    ),
                  ),
                  for (var i = 0; i < _steps.length; i++)
                    Expanded(
                      flex: 21,
                      child: Container(
                        padding: EdgeInsets.only(
                          left: 28,
                          right: i == 2 ? 0 : 20,
                        ),
                        decoration: BoxDecoration(
                          border: Border(
                            left: BorderSide(color: divider, width: 1.5),
                          ),
                        ),
                        child: step(i),
                      ),
                    ),
                ],
              ),
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              intro,
              const SizedBox(height: 8),
              for (var i = 0; i < _steps.length; i++) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 18),
                  child: Divider(height: 1, color: divider),
                ),
                step(i),
              ],
            ],
          );
        },
      ),
    );
  }
}
