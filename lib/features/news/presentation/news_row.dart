import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/links/url_opener.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/statement.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../domain/news_age.dart';
import '../domain/news_feed.dart';
import 'news_age_format.dart';

/// One headline: source and age, the sentiment marker, and the title.
///
/// **The whole row is the tap target** (decision 5 of #33). It opens the
/// article through [urlOpenerProvider], synchronously in the tap handler —
/// on the web a new tab only opens while the browser still counts the tap
/// as a gesture. Its accessible name reads the headline and says that it
/// leaves the app.
///
/// **The age is the row's date, not a figure.** It is read together with
/// the headline and needs no insight sentence of its own (CLAUDE.md §5,
/// the Evidence of #33).
class NewsRow extends ConsumerWidget {
  const NewsRow({super.key, required this.item, required this.now});

  final NewsItem item;

  /// The moment the ages are stated against — the screen's clock.
  final DateTime now;

  /// Most lines a title may take before it ends in an ellipsis.
  static const int titleMaxLines = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppL10n.of(context);
    final age = newsAgeAgo(l10n, NewsAge.between(item.publishedAt, now));
    final sentiment = item.sentiment.label(l10n);
    void open() => ref.read(urlOpenerProvider)(item.url);

    return Semantics(
      link: true,
      label: l10n.newsRowSemantics(item.title, item.source, age, sentiment),
      // `excludeSemantics` drops the InkWell's own tap action with its
      // label, so the action is restated here: without it a screen reader
      // announces a link that cannot be activated.
      onTap: open,
      excludeSemantics: true,
      child: InkWell(
        onTap: open,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.s4),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: scheme.outline)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.s2,
                runSpacing: AppSpacing.s2,
                children: [
                  Text(
                    '${item.source} · $age'.toUpperCase(),
                    style: AppTypography.monoCaption.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  StatusBadge(
                    label: sentiment,
                    tone: item.sentiment.tone,
                    color: item.sentiment.tone.colorFor(theme.brightness),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.s2),
              Text(
                item.title,
                maxLines: titleMaxLines,
                overflow: TextOverflow.ellipsis,
                // A headline is a heading, not prose: the body role at
                // weight 600 and line height 1.4 — the design system's
                // `body-headline` type style, which its `NewsCard` row is
                // built on.
                style: AppTypography.bodyLarge.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
