import 'package:flutter/material.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/brand_icon.dart';

/// A titled group of [SettingsRow]s — the design system's
/// `SettingsSection`: a mono label above a single outlined card whose rows
/// are separated by hairlines.
class SettingsSection extends StatelessWidget {
  const SettingsSection({super.key, required this.title, required this.rows});

  /// Localised group title. Rendered upper-case, as the design system's
  /// `.settings-section__title` does.
  final String title;

  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.s3),
          child: Text(
            title.toUpperCase(),
            style: AppTypography.monoCaption.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        // A [Material], not a painted box: the fill and the ink of an
        // interactive row have to come from the same layer. A
        // [DecoratedBox] paints its background over the ink of whatever
        // Material sits above it in the tree, which leaves a row's
        // pressed state set in the widget and invisible on screen.
        Material(
          color: scheme.surface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radius),
            side: BorderSide(color: scheme.outline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0)
                  Divider(height: 1, thickness: 1, color: scheme.outline),
                rows[i],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// One line inside a [SettingsSection].
///
/// Three shapes, all of them here rather than in three widgets, because
/// the design draws one row: a label with an optional description on the
/// left, and on the right either a [value], a [trailing] control, or —
/// when [onTap] is set — a value plus the chevron that says it opens
/// something.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.label,
    this.description,
    this.value,
    this.trailing,
    this.onTap,
    this.hint,
  }) : assert(
         trailing == null || value == null,
         'a row carries either a control or a value, not both',
       );

  final String label;
  final String? description;

  /// The current setting, shown in the mono role.
  final String? value;

  /// A control that sets the row's value in place, such as an
  /// `AppSegmentedControl`.
  final Widget? trailing;

  /// Set when the row opens something — a picker, a sheet, a page in the
  /// browser. Adds the chevron and the tap target; without it the row is
  /// a label, not a control.
  final VoidCallback? onTap;

  /// What activating the row does, for a screen reader, when the label
  /// alone does not say it — a link says that it leaves the app. Read
  /// after the label; it adds nothing to the visible copy.
  final String? hint;

  /// `--touch-min`.
  static const double minHeight = 44;

  /// Chevron size, as the design system uses it next to a value.
  static const double chevronSize = 12;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: AppTypography.bodyLarge.copyWith(color: scheme.onSurface),
        ),
        if (description != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              description!,
              style: AppTypography.bodySmall.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );

    // The design system owns one chevron and turns it where it has to
    // point: its `SettingsRow` and its `PreferenceLink` both draw the
    // `chevron-down` glyph at `rotate(-90deg)`, the same character for a
    // row that opens a sheet and for a row that leads away. Turning it
    // here is what keeps the set at ten — a `chevron-right.svg` would be
    // a second file for a character the design system already has, which
    // is what #78 stopped.
    final Widget? chevron = onTap == null || trailing != null
        ? null
        : RotatedBox(
            quarterTurns: 3,
            child: BrandIcon(
              UiGlyph.chevronDown,
              size: chevronSize,
              color: scheme.onSurfaceVariant,
            ),
          );

    final Widget? end = switch ((trailing, value)) {
      (final Widget control?, _) => control,
      (_, final String current?) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            current,
            style: AppTypography.monoValue.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          if (chevron != null) ...[
            const SizedBox(width: AppSpacing.s2),
            chevron,
          ],
        ],
      ),
      // A row that opens something and states no value — the About links
      // carry their address or a sentence in the description line, or only
      // their label, so the chevron is the whole right-hand side.
      _ => chevron,
    };

    // Side by side while the text and the control both fit at their
    // natural widths, stacked when they do not.
    //
    // [OverflowBar] makes that decision by measuring the two of them
    // against the width the row actually has, so it is the copy that
    // decides: a German label and its longer description stack at a width
    // where the English pair still sits on one line, and the fifteen
    // languages after them need no threshold of their own. A pixel
    // constant here would be a guess about text it has never seen — and
    // it would read like a layout breakpoint, which this is not.
    //
    // A bare chevron is the exception and never stacks. It is a glyph of
    // [chevronSize], not a control with a width of its own, and a sentence
    // in the description is wider than a phone row at its natural width:
    // stacked, the chevron would sit on a line of its own, pointing at
    // nothing. The text wraps beside it instead.
    final bool bareChevron =
        chevron != null && trailing == null && value == null;
    final Widget body = switch (end) {
      null => Align(alignment: Alignment.centerLeft, child: text),
      final Widget glyph when bareChevron => Row(
        children: [
          Expanded(child: text),
          const SizedBox(width: AppSpacing.s4),
          glyph,
        ],
      ),
      final Widget control => Center(
        child: OverflowBar(
          alignment: MainAxisAlignment.spaceBetween,
          overflowAlignment: OverflowBarAlignment.start,
          spacing: AppSpacing.s4,
          overflowSpacing: AppSpacing.s3,
          children: [text, control],
        ),
      ),
    };

    return _tappable(scheme, body);
  }

  /// [body] inside the row's padding and minimum height, and — when the
  /// row opens something — its tap target, hint and pressed state.
  Widget _tappable(ColorScheme scheme, Widget body) {
    final content = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s4,
        vertical: AppSpacing.s3,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: minHeight),
        child: body,
      ),
    );

    if (onTap == null) return content;

    return MergeSemantics(
      child: Semantics(
        button: true,
        hint: hint,
        child: InkWell(
          onTap: onTap,
          hoverColor: scheme.surfaceContainerHighest,
          // Pressing reads as the same fill as hovering, and there is no
          // ripple: the design system states one interactive row and
          // gives it a background change, not an expanding circle. Its
          // `--press-scale` token belongs to buttons that have an edge to
          // shrink — a row inside a clipped card would pull away from its
          // own dividers.
          highlightColor: scheme.surfaceContainerHighest,
          splashFactory: NoSplash.splashFactory,
          child: content,
        ),
      ),
    );
  }
}
