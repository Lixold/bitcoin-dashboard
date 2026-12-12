import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/format/age_format.dart';
import '../../../core/format/money_format.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/time/clock.dart';
import '../../../core/widgets/loading_skeleton.dart';
import '../../../core/widgets/notice_pill.dart';
import '../../../core/widgets/statement.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../settings/data/money_display_provider.dart';
import '../domain/price_origin.dart';
import '../domain/price_tick.dart';
import '../domain/sats_quote.dart';

/// The price, in the reader's currency, with the sats line under it and
/// one sentence that says which market it comes from and what was done
/// with it.
///
/// **The header is a statement eyebrow like every other** (#229): the label
/// with its live dot, and under it the time of the price, the source that
/// answered and — for the mempool.space fallback, which dates its own
/// price — how old that price is (#134). While loading, and when both
/// sources failed before any price arrived, the second line carries that
/// state instead: nothing answered, so there is no source to name. A
/// failure after a price keeps that price on screen, with its time and
/// source, under the error colour.
///
/// **The pair is not in the header.** The header says when and from whom;
/// the sentence under the amount says which market and whether the amount
/// was converted from it, with the date of the rate it was converted with.
/// [PriceOriginSentence] decides that copy; the hero renders it.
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
    final locale = Localizations.localeOf(context).toLanguageTag();
    final money = ref.watch(moneyDisplayProvider);
    final now = ref.watch(clockProvider)();

    final tick = money.isPending ? null : tickAsync.value;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        StatementCategory(
          label: l10n.priceLive,
          // The dot claims the price is being observed right now, so it
          // appears only when there is an observation to point at — and
          // an observation the reader cannot be shown yet is not one.
          isLive: tick != null,
          trailing: switch ((tick, tickAsync)) {
            (final PriceTick observed, _) => [
              formatStamp(locale, observed.observedAt),
              observed.source.displayName,
              // The age is stated, not judged: no tone, no band (#134).
              if (observed.source.statesItsOwnTime)
                formatAge(l10n, observed.ageAt(now)),
            ],
            (_, AsyncError()) => [l10n.priceError],
            _ => [l10n.priceLoading],
          },
          trailingTone: tickAsync.hasError
              ? StatementTone.negative
              : StatementTone.neutral,
        ),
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

/// The figure, the sats line under it, a warning where the conversion
/// needs one, and the sentence that says where the figure comes from.
///
/// Only the figure is certain: the sats line falls away for a price that
/// cannot be divided into, and the warning for a conversion that went as
/// intended.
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
    final warning = _fxWarning(l10n, money, now);
    final origin = PriceOriginSentence.of(
      l10n: l10n,
      locale: locale,
      tick: tick,
      money: money,
      now: now,
    );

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
        if (warning != null) ...[
          const SizedBox(height: AppSpacing.s4),
          warning,
        ],
        if (origin != null) ...[
          const SizedBox(height: AppSpacing.s4),
          InsightPill(
            category: origin.category,
            text: origin.text,
            tone: StatementTone.neutral,
          ),
        ],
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

/// The amber warning, for the two conversion states that need one: a rate
/// the ECB failed to renew, and a conversion that could not be made at all.
///
/// Everything else the reader needs to know about the conversion — which
/// market, whether it was converted, the date of the rate — is in the
/// sentence under it, so a conversion that went as intended has no pill
/// (#229). Both warnings carry the alert glyph; the amounts stay on screen.
Widget? _fxWarning(AppL10n l10n, MoneyDisplay money, DateTime now) {
  switch (money.state) {
    case MoneyDisplayState.pending:
    case MoneyDisplayState.source:
      return null;

    case MoneyDisplayState.unavailable:
      return NoticePill(
        text: l10n.priceFxUnavailable.toUpperCase(),
        showAlert: true,
      );

    case MoneyDisplayState.converted:
      final rates = money.rates!;
      if (!rates.isStaleAt(now)) return null;
      return NoticePill(
        text: l10n.priceFxStale(rates.ageAt(now).inDays).toUpperCase(),
        showAlert: true,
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
