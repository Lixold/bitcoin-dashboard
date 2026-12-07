import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/time/clock.dart';
import '../../../core/widgets/app_header.dart';
import '../../../core/widgets/statement.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../data/news_provider.dart';
import '../domain/news_age.dart';
import '../domain/news_language.dart';
import 'news_age_format.dart';
import 'news_row.dart';
import 'news_section_states.dart';

/// News section — the latest Bitcoin headlines in the app's language, each
/// with its source, its age and the tone of its wording, opening the
/// article in the system browser on tap (#33).
///
/// **The list is the statement.** There is no header sentence, no tone
/// summary and no threshold above it (decision 3): every row is backed by
/// one item of `news-{lang}.json` and nothing is derived from the set.
///
/// Five states: loading (nothing cached yet), error (nothing cached and
/// the fetch failed), empty (a valid list with no items), data, and stale
/// — the cached list with one line that says how old it is.
///
/// No pull-to-refresh: the list follows its producers' fifteen minutes on
/// its own (decision 6).
class NewsScreen extends ConsumerWidget {
  const NewsScreen({super.key});

  /// Reading width of the list. Rows carry a headline and one line of
  /// metadata; wider lines are harder to track.
  static const double listMaxWidth = Statement.evidenceMaxWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final language = NewsLanguage.forLocale(Localizations.localeOf(context));
    final reading = ref.watch(newsProvider(language));
    final l10n = AppL10n.of(context);

    final List<Widget> body = reading.when(
      loading: () => const [NewsLoading()],
      error: (_, _) => [
        NewsError(onRetry: () => ref.invalidate(newsProvider(language))),
      ],
      data: (value) => _dataBody(context, ref, value),
    );

    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final horizontalPad =
              constraints.maxWidth >= AppSpacing.tabletBreakpoint
              ? AppSpacing.screenMarginTablet
              : AppSpacing.screenMarginMobile;

          return ListView(
            padding: EdgeInsets.fromLTRB(
              horizontalPad,
              AppSpacing.s5,
              horizontalPad,
              AppSpacing.screenFootClearance,
            ),
            children: [
              // No currency pill: headlines carry no fiat amount.
              const AppHeader(currency: null),
              const SizedBox(height: AppSpacing.s6),
              StatementCategory(label: l10n.newsCategory),
              const SizedBox(height: AppSpacing.s4),
              for (final child in body)
                Align(
                  alignment: Alignment.centerLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: listMaxWidth),
                    child: child,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _dataBody(
    BuildContext context,
    WidgetRef ref,
    NewsReading reading,
  ) {
    final l10n = AppL10n.of(context);
    // Read rather than called directly: both the stale rule and every
    // row's age are comparisons against now, and a test has to be able to
    // say which now it means. The screen rebuilds with each refresh, so the
    // ages move in the provider's fifteen-minute steps, not by the minute.
    final now = ref.watch(clockProvider)().toUtc();
    final feed = reading.feed;

    return [
      if (reading.isStaleAt(now)) ...[
        NewsStaleNotice(
          text: l10n.newsStaleNotice(
            newsDuration(l10n, NewsAge.between(feed.fetchedAt, now)),
          ),
        ),
        const SizedBox(height: AppSpacing.s4),
      ],
      if (feed.items.isEmpty)
        const NewsEmpty()
      else
        _TopRule(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final item in feed.items)
                NewsRow(key: ValueKey(item.id), item: item, now: now),
            ],
          ),
        ),
    ];
  }
}

/// The hairline above the first row; every row draws its own below.
class _TopRule extends StatelessWidget {
  const _TopRule({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: Theme.of(context).colorScheme.outline),
        ),
      ),
      child: child,
    );
  }
}
