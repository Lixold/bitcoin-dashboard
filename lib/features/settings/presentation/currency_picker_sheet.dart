import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/money_format.dart';
import '../../../core/fx/fx_provider.dart';
import '../../../core/theme/app_sizes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/loading_skeleton.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../data/settings_controller.dart';
import '../domain/currency_search.dart';

/// Slide-up picker listing every currency the published rates reach, with
/// a field that narrows the list by code or name.
///
/// **One sheet, two entries.** The header pill on a section screen and the
/// currency row in settings open this same sheet. A second picker would be
/// a second place to keep the list, the order and the selected marker in
/// step, and they would drift the first time one of them changed.
///
/// **The list is the payload's, not a constant in the code.** Thirty codes
/// written out here would be a second copy of something the producer
/// already publishes, and it would go wrong the first time the ECB drops a
/// currency — the app would offer a code no rate can honour. `FxRates`
/// filters the producer's own list down to what it can actually convert
/// into, and this sheet shows that.
///
/// **Thirty rows are searched, not scrolled.** A reader who knows the
/// currency as "Franken" or "Złoty" and not as its code types a few
/// letters; `matchCurrencies` narrows the list in the producer's order.
/// The field sits under the title and stays put while the list scrolls.
/// It does not take focus on open: on a phone the keyboard would cover
/// half the list every time the sheet appears, and the field is one tap
/// away. While the list loads or is unavailable the field stays in place
/// but is disabled — there is nothing to search yet.
///
/// The sheet follows the vocabulary of the language picker — same
/// surface, same 32 px top radius, same drag handle and mono header — so
/// the app gains no second sheet language. Its search field, rows and
/// no-match state are drawn in the slice design of #224.
class CurrencyPickerSheet extends ConsumerStatefulWidget {
  const CurrencyPickerSheet({super.key});

  /// Opens the sheet and returns once it is closed.
  static Future<void> show(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: scheme.surface,
      showDragHandle: false,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: AppSizes.sheetMaxWidth),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppSizes.sheetRadius),
        ),
      ),
      builder: (context) => const CurrencyPickerSheet(),
    );
  }

  /// Share of the height left above the on-screen keyboard that the list
  /// may take before it scrolls inside the sheet. Thirty rows do not fit on
  /// a phone, and a sheet that runs off the bottom hides the selected one
  /// as often as not. With the keyboard down the whole screen is left.
  static const double maxHeightFactor = 0.6;

  @override
  ConsumerState<CurrencyPickerSheet> createState() =>
      _CurrencyPickerSheetState();
}

class _CurrencyPickerSheetState extends ConsumerState<CurrencyPickerSheet> {
  final TextEditingController _query = TextEditingController();

  @override
  void initState() {
    super.initState();
    _query.addListener(_onQueryChanged);
  }

  @override
  void dispose() {
    _query
      ..removeListener(_onQueryChanged)
      ..dispose();
    super.dispose();
  }

  void _onQueryChanged() => setState(() {});

  void _choose(String code) {
    // The write goes to the local Hive box and the sheet does not wait for
    // it: the state is set synchronously, so the screen behind is already
    // correct when this closes.
    unawaited(
      ref.read(settingsControllerProvider.notifier).setFiatCurrency(code),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppL10n.of(context);
    final viewPadding = MediaQuery.viewPaddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final selected = ref.watch(
      settingsControllerProvider.select((settings) => settings.fiatCurrency),
    );
    final ratesAsync = ref.watch(fxRatesProvider);

    // An empty document reaches the reader as the unreachable one does:
    // there is no currency to offer either way, and the two have the same
    // remedy.
    final codes = switch (ratesAsync) {
      AsyncValue(:final value?) when value.currencies.isNotEmpty =>
        value.currencies,
      _ => null,
    };
    final matches = codes == null
        ? null
        : matchCurrencies(
            codes,
            _query.text,
            (code) => currencyName(code, l10n),
          );

    return Padding(
      // The sheet rides above the on-screen keyboard. While the keyboard is
      // up it already covers the system's bottom inset, so that inset is
      // not added a second time.
      padding: EdgeInsets.fromLTRB(
        AppSpacing.s5,
        AppSpacing.s5,
        AppSpacing.s5,
        AppSpacing.s5 + (keyboard > 0 ? keyboard : viewPadding.bottom),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: 48,
            height: 4,
            margin: const EdgeInsets.only(bottom: AppSpacing.s5),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: scheme.outline,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Text(
            l10n.settingsCurrencyPickerTitle,
            textAlign: TextAlign.center,
            style: AppTypography.monoCaption.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.s5),
          _SearchField(
            controller: _query,
            hint: l10n.settingsCurrencySearchHint,
            enabled: matches != null,
            // Enter is a shortcut only where it cannot guess: with one row
            // left there is nothing to choose between.
            onSubmitted: () {
              if (matches != null && matches.length == 1) {
                _choose(matches.single);
              }
            },
          ),
          const SizedBox(height: AppSpacing.s4),
          Flexible(
            child: switch ((matches, ratesAsync)) {
              (final List<String> found, _) when found.isNotEmpty => _Options(
                codes: found,
                selected: selected,
                maxHeight:
                    (MediaQuery.sizeOf(context).height - keyboard) *
                    CurrencyPickerSheet.maxHeightFactor,
                onChoose: _choose,
              ),
              (List<String>(), _) => _Note(
                message: l10n.settingsCurrencySearchNoMatch(_query.text.trim()),
              ),
              (null, AsyncLoading()) => const _ListSkeleton(),
              _ => _Note(message: l10n.settingsCurrencyPickerUnavailable),
            },
          ),
        ],
      ),
    );
  }
}

/// The field the list is narrowed with.
///
/// Drawn after the design system's `InputField` — mono type, an 8 px
/// corner, a hairline that turns primary on focus and stays primary while
/// the field holds a query — with a hint and no glyph: the icon set has no
/// magnifier, and one drawn here would be a glyph the design system does
/// not own.
class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.hint,
    required this.enabled,
    required this.onSubmitted,
  });

  final TextEditingController controller;
  final String hint;
  final bool enabled;
  final VoidCallback onSubmitted;

  /// The touch-target floor the design system sets for every control.
  static const double minHeight = 44;

  /// The design system's opacity step for something present but not in
  /// play.
  static const double disabledOpacity = 0.4;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    OutlineInputBorder border(Color colour) => OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppSpacing.inputRadius),
      borderSide: BorderSide(color: colour),
    );

    // Primary while the field holds a query, as well as while it has focus:
    // a narrowed list should say what narrowed it even after the keyboard
    // is gone.
    final holdsQuery = controller.text.isNotEmpty;

    final field = TextField(
      controller: controller,
      enabled: enabled,
      textInputAction: TextInputAction.search,
      autocorrect: false,
      enableSuggestions: false,
      onSubmitted: (_) => onSubmitted(),
      // Enter that chooses nothing keeps the field focused, so the reader
      // can go on typing; Enter that chooses closes the sheet anyway.
      onEditingComplete: () {},
      style: AppTypography.monoInput.copyWith(color: scheme.onSurface),
      cursorColor: scheme.primary,
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: AppTypography.monoInput.copyWith(
          color: scheme.onSurfaceVariant,
        ),
        filled: true,
        // The page colour, sunk below the sheet's surface: the design
        // system's input sits on `--background`.
        fillColor: theme.scaffoldBackgroundColor,
        isDense: true,
        constraints: const BoxConstraints(minHeight: minHeight),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.s3,
          vertical: AppSpacing.s3,
        ),
        enabledBorder: border(holdsQuery ? scheme.primary : scheme.outline),
        focusedBorder: border(scheme.primary),
        disabledBorder: border(scheme.outline),
      ),
    );

    // Disabled reads as a whole: hint, fill and outline recede together,
    // at the system's "excluded" step.
    return enabled ? field : Opacity(opacity: disabledOpacity, child: field);
  }
}

/// The currencies themselves, scrollable once they do not fit.
class _Options extends StatelessWidget {
  const _Options({
    required this.codes,
    required this.selected,
    required this.maxHeight,
    required this.onChoose,
  });

  final List<String> codes;
  final String selected;
  final double maxHeight;
  final ValueChanged<String> onChoose;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toLanguageTag();
    final l10n = AppL10n.of(context);

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: ListView(
        shrinkWrap: true,
        children: [
          for (final code in codes)
            _CurrencyOption(
              code: code,
              name: currencyName(code, l10n),
              symbol: currencySymbol(locale, code),
              isSelected: code == selected,
              onTap: () => onChoose(code),
            ),
        ],
      ),
    );
  }
}

/// One currency in the sheet: the code, its name, and the symbol it will
/// be set in.
///
/// **The code leads, the name says what it is, the symbol follows.** Eight
/// of the thirty codes share the dollar sign, so the symbol alone would not
/// tell two of them apart; the code is the unambiguous half. The name is
/// there for the reader who does not know the code — "Franken" rather than
/// CHF — and it is what the search matches besides the code. `intl` has no
/// localised currency names, so they come from the ARB files through
/// `currencyName`; a code the app has no name for yet shows its code
/// alone.
///
/// The selection is marked the way the rest of the system marks a current
/// choice — `surfaceContainerHighest` behind a `primary` label. The icon
/// set has ten glyphs and no check mark, and this is not the slice that
/// adds an eleventh.
class _CurrencyOption extends StatelessWidget {
  const _CurrencyOption({
    required this.code,
    required this.name,
    required this.symbol,
    required this.isSelected,
    required this.onTap,
  });

  final String code;
  final String? name;
  final String symbol;
  final bool isSelected;
  final VoidCallback onTap;

  /// The column the code sits in, so the names start on one line down
  /// the list whatever the width of the three letters before them. It is
  /// a floor, not a cap: a face that sets a code wider pushes its name
  /// along rather than breaking the code over two lines.
  static const double codeWidth = 48;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colour = isSelected ? scheme.primary : scheme.onSurface;

    return Semantics(
      selected: isSelected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppSpacing.radius),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.s4,
            vertical: AppSpacing.s3,
          ),
          decoration: BoxDecoration(
            color: isSelected
                ? scheme.surfaceContainerHighest
                : Colors.transparent,
            borderRadius: BorderRadius.circular(AppSpacing.radius),
          ),
          child: Row(
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: codeWidth),
                child: Text(
                  code,
                  maxLines: 1,
                  softWrap: false,
                  style: AppTypography.bodyLarge.copyWith(color: colour),
                ),
              ),
              const SizedBox(width: AppSpacing.s3),
              Expanded(
                child: Text(
                  name ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodyMedium.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.s3),
              Text(
                symbol,
                style: AppTypography.monoValue.copyWith(
                  color: isSelected ? scheme.primary : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The list while it is being fetched.
class _ListSkeleton extends StatelessWidget {
  const _ListSkeleton();

  /// Enough rows to read as a list rather than as one stray bar.
  static const int rows = 5;

  @override
  Widget build(BuildContext context) {
    return Column(
      // Sized by its rows: the list slot is flexible now, and a column
      // that took the room offered would pull the sheet up to full height.
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < rows; i++)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpacing.s2),
            child: LoadingSkeleton(height: 20),
          ),
      ],
    );
  }
}

/// One line in place of the list: no currency matches the query, or there
/// is no list to show and the setting stays as it is.
class _Note extends StatelessWidget {
  const _Note({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s4,
        vertical: AppSpacing.s3,
      ),
      child: Text(
        message,
        style: AppTypography.bodySmall.copyWith(color: scheme.onSurfaceVariant),
      ),
    );
  }
}
