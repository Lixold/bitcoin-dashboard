import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../settings/data/money_display_provider.dart';
import '../../../core/format/money_format.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/time/clock.dart';
import '../../../core/widgets/loading_skeleton.dart';
import '../../../core/widgets/statement.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../domain/price_tick.dart';
import '../domain/sats_quote.dart';
import 'price_statement_parts.dart';

/// The price, in the reader's currency, with the sats line under it and
/// the rate it was converted with dated below that.
///
/// **The price says where it comes from** (#134): a line under the label
/// names the source that answered and the pair it quoted, and for the
/// mempool.space fallback how old that price is. There is no line while
/// loading, or when both sources failed before any price arrived — nothing
/// answered, so there is no source to name. A failure after a price keeps
/// that price on screen, with its source line, under the error colour.
///
/// **Two things have to arrive before there is an amount to show**: the
/// observation from a price source and, when the reader has picked something
/// other than the source currency, the rate from the CDN. A price shown
/// before the rate lands would be dollars under a euro heading, or euros
/// under a claim that the conversion failed; neither is true yet, so the
/// hero waits with the skeleton it already had. A reader who never left
/// USD waits for nothing — there is no rate in that path.
class PriceHero extends ConsumerWidget {
  const PriceHero({super.key, required this.tickAsync});

  final AsyncValue<PriceTick> tickAsync;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppL10n.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final money = ref.watch(moneyDisplayProvider);
    final now = ref.watch(clockProvider)();

    final tick = money.isPending ? null : tickAsync.value;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            // The dot claims the price is being observed right now, so it
            // appears only when there is an observation to point at — and
            // an observation the reader cannot be shown yet is not one.
            if (tick != null) ...[
              LiveDot(color: AppColors.positiveFor(theme.brightness)),
              const SizedBox(width: AppSpacing.s2),
            ],
            Expanded(
              child: Text(
                switch ((tick, tickAsync)) {
                  (final PriceTick observed, _) => l10n.priceHeroLabel(
                    DateFormat.yMMMd(
                      locale,
                    ).add_Hm().format(observed.observedAt.toLocal()),
                  ),
                  (_, AsyncError()) => l10n.priceError,
                  _ => l10n.priceLoading,
                },
                style: AppTypography.monoCaption.copyWith(
                  color: tickAsync.hasError
                      ? AppColors.negativeFor(theme.brightness)
                      : scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        if (tick != null) ...[
          const SizedBox(height: AppSpacing.s1),
          _SourceLine(tick: tick, now: now),
        ],
        const SizedBox(height: AppSpacing.s2),
        if (tick != null)
          _HeroAmount(tick: tick, money: money, now: now)
        // **No zero while loading.** A formatted `$0.00` in the hero is
        // a number a reader can mistake for a price, which is the
        // placeholder CLAUDE.md §5 rules out. The skeleton holds the
        // same space and claims nothing.
        else if (tickAsync.hasError)
          const SizedBox.shrink()
        else
          const _HeroSkeleton(),
      ],
    );
  }
}

/// Which source answered and which pair it quoted, and — for a source
/// that dates its own price — how old that price is.
///
/// Set in the label's caption style and indented to the label's text, so
/// it reads as the second half of that label: the first says when, this
/// one says from where. The age is stated, not judged: no tone, no band
/// (#134, decision 7).
class _SourceLine extends StatelessWidget {
  const _SourceLine({required this.tick, required this.now});

  final PriceTick tick;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    final scheme = Theme.of(context).colorScheme;
    final source = tick.source.displayName;
    final text = tick.source.statesItsOwnTime
        ? l10n.priceSourceAged(
            source,
            tick.pair,
            priceAge(l10n, tick.ageAt(now)),
          )
        : l10n.priceSource(source, tick.pair);
    return Padding(
      padding: const EdgeInsets.only(left: LiveDot.defaultSize + AppSpacing.s2),
      child: Text(
        text,
        style: AppTypography.monoCaption.copyWith(
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// The figure, the sats line under it, and where the rate behind it comes
/// from.
///
/// Only the figure is certain: the sats line falls away for a price that
/// cannot be divided into, and the rate note for rates that have not
/// arrived yet.
class _HeroAmount extends StatelessWidget {
  const _HeroAmount({
    required this.tick,
    required this.money,
    required this.now,
  });

  final PriceTick tick;
  final MoneyDisplay money;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final from = tick.quoteCurrency;
    final displayed = money.displayedAmount(tick.price, from: from);
    final sats = satsPerUnit(displayed);
    final notice = _fxNotice(l10n, locale, money, now);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _PriceLine(price: money.format(locale, tick.price, from: from)),
        if (sats != null) ...[
          const SizedBox(height: AppSpacing.s3),
          _SatsLine(
            text: l10n.priceSatsPerUnit(
              currencySymbol(locale, money.displayedCurrency(from)),
              formatSats(locale, sats),
            ),
          ),
        ],
        if (notice != null) ...[const SizedBox(height: AppSpacing.s4), notice],
      ],
    );
  }
}

/// The price read the other way round: what one unit of the reader's
/// currency buys.
///
/// **Evidence for the price, not a statement of its own.** It reports the
/// same fact in the other unit, so it carries no category, no verdict and
/// no insight sentence — the sentence it would need is the one the price
/// above it already has.
class _SatsLine extends StatelessWidget {
  const _SatsLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Text(
      text,
      style: AppTypography.monoValue.copyWith(
        color: scheme.onSurfaceVariant,
        fontFeatures: AppTypography.figureFeatures,
      ),
    );
  }
}

/// Where the conversion stands, in the one shape this screen gives a
/// remark.
///
/// One remark per state, and none at all while the rates are on their way:
/// there is no amount on screen to qualify then, so it returns `null`
/// rather than claiming either success or failure.
///
/// Two of the four are amber and carry the alert glyph — a rate the ECB
/// failed to renew, and a conversion that could not be made at all. The
/// other two state a fact about figures that are exactly as intended.
Widget? _fxNotice(
  AppL10n l10n,
  String locale,
  MoneyDisplay money,
  DateTime now,
) {
  switch (money.state) {
    case MoneyDisplayState.pending:
      return null;

    case MoneyDisplayState.source:
      return PriceNoticePill(
        text: l10n.priceFxSourceCurrency.toUpperCase(),
        tone: PriceNoticeTone.neutral,
      );

    case MoneyDisplayState.unavailable:
      return PriceNoticePill(
        text: l10n.priceFxUnavailable.toUpperCase(),
        showAlert: true,
      );

    case MoneyDisplayState.converted:
      final rates = money.rates!;
      if (rates.isStaleAt(now)) {
        return PriceNoticePill(
          text: l10n.priceFxStale(rates.ageAt(now).inDays).toUpperCase(),
          showAlert: true,
        );
      }
      // Formatted without `toLocal()`: the stamp is UTC and the line says
      // so, because that is the zone the ECB publishes in. The weekday is
      // added once the rate is not from today — it is what explains a gap
      // the ECB's calendar left, and on the day itself it says nothing.
      final date = DateFormat.yMMMd(locale).format(rates.fetchedAt);
      final time = DateFormat.Hm(locale).format(rates.fetchedAt);
      final text = rates.isFromDayOf(now)
          ? l10n.priceFxAsOf(date, time)
          : l10n.priceFxAsOfWeekday(
              DateFormat.EEEE(locale).format(rates.fetchedAt),
              date,
              time,
            );
      return PriceNoticePill(
        text: text.toUpperCase(),
        tone: PriceNoticeTone.neutral,
      );
  }
}

class _HeroSkeleton extends StatelessWidget {
  const _HeroSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LoadingSkeleton(width: 260, height: 56, radius: 8),
        SizedBox(height: AppSpacing.s3),
        LoadingSkeleton(width: 160, height: 14),
      ],
    );
  }
}

class _PriceLine extends StatelessWidget {
  const _PriceLine({required this.price});

  final String price;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Text(
      price,
      style: AppTypography.displayHero.copyWith(
        color: scheme.onSurface,
        fontSize: AppTypography.heroFontSize(MediaQuery.sizeOf(context).width),
        fontFeatures: AppTypography.figureFeatures,
      ),
    );
  }
}
