import 'package:flutter/material.dart';

import '../../../core/format/percent_format.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_sizes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/brand_icon.dart';
import '../../../core/widgets/info_sheet.dart';
import '../../../core/widgets/progress_meter.dart';
import '../../../core/widgets/statement.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../navigation/domain/nav_section.dart';
import '../domain/network_health_snapshot.dart';
import '../domain/node_count.dart';
import 'network_statement_parts.dart';
import 'node_count_format.dart';

/// How many reachable full nodes carry the network.
///
/// **The verdict hangs on the figure, not on its movement.** That many
/// reachable nodes is what "no single actor can control the network"
/// rests on; a count that rose 0.3 % overnight says nothing about
/// controllability. So the word stands whenever a count arrives, and the
/// 24 h change is context underneath it.
class NodesStatement extends StatelessWidget {
  const NodesStatement({
    super.key,
    required this.snapshot,
    required this.stamp,
  });

  final NetworkHealthSnapshot snapshot;

  /// The section's data stamp, formatted once for both statements.
  final String stamp;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppL10n.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final nodes = snapshot.fullNodes;

    final Widget? evidence;
    if (nodes == null) {
      evidence = const _NodesUnavailable();
    } else if (snapshot.sources.isEmpty) {
      evidence = null;
    } else {
      evidence = _NodeSources(sources: snapshot.sources);
    }

    return Statement(
      category: StatementCategory(
        label: l10n.networkNodesCategory,
        // No live dot. The producer runs once a day, so this figure is
        // never a currently observed one — see the note in [LiveDot].
        trailing: [l10n.networkNodesAsOf(stamp)],
      ),
      notice: nodes == null || nodes.hasChange
          ? null
          : NetworkNoticePill(
              text: l10n.networkNodesTrendUnknownNotice,
              // Neutral, not warning: the figure above the notice is
              // current, only the comparison to it is missing.
              color: AppColors.neutralFor(theme.brightness),
            ),
      verdict: nodes == null
          ? null
          : StatementVerdict(
              verdict: l10n.networkNodesVerdictSecure,
              // No badge. A second word here could only name a
              // direction, and the direction carries no verdict.
              tone: StatementTone.positive,
              infoLabel: l10n.networkNodesInfoTrigger,
              onInfo: () => showInfoSheet(
                context,
                title: l10n.networkNodesInfoTitle,
                body: l10n.networkNodesInfoBody,
              ),
            ),
      figures: nodes == null ? null : _NodeFigure(nodes: nodes, locale: locale),
      insight: nodes == null
          ? null
          : InsightPill(
              category: l10n.networkNodesInsightCategory,
              text: l10n.networkNodesInsight(
                formatNodeCount(locale, nodes.count),
              ),
              tone: StatementTone.positive,
            ),
      evidence: evidence,
    );
  }
}

/// The count, with its 24 h change as a muted line underneath.
///
/// **No meter and no threshold line.** A count has no denominator: there
/// is no canonical number of reachable nodes that makes a network safe,
/// and a bar would assert a scale that does not exist. [ProgressMeter]'s
/// own documentation says its fill is a share of a fixed reference —
/// there is none here. No sparkline either: the payload carries a value,
/// not a series.
class _NodeFigure extends StatelessWidget {
  const _NodeFigure({required this.nodes, required this.locale});

  final NodeCount nodes;
  final String locale;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppL10n.of(context);
    final neutral = AppColors.neutralFor(theme.brightness);
    final change = nodes.percentChange24h;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.networkNodesFigureLabel.toUpperCase(),
          style: AppTypography.monoLabel.copyWith(color: neutral),
        ),
        const SizedBox(height: AppSpacing.s2),
        Text(
          formatNodeCount(locale, nodes.count),
          style: AppTypography.displayLarge.copyWith(
            color: scheme.onSurface,
            fontFeatures: AppTypography.figureFeatures,
          ),
        ),
        const SizedBox(height: AppSpacing.s3),
        Text(
          change == null
              ? l10n.networkNodesChangeUnavailable
              : l10n.networkNodesChange24h(
                  '${formatSignedPercent(locale, change)} %',
                ),
          style: AppTypography.monoValue.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// The evidence behind the node figure: who says so.
///
/// The names from `_meta.sources` and nothing else — no derivation, no
/// producer cadence, and no repeat of the stamp the category already
/// carries.
class _NodeSources extends StatelessWidget {
  const _NodeSources({required this.sources});

  final List<String> sources;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppL10n.of(context);

    return Text(
      [l10n.networkNodesSourcesTitle, ...sources].join(' · ').toUpperCase(),
      style: AppTypography.monoCaption.copyWith(color: scheme.onSurfaceVariant),
    );
  }
}

/// No count in the payload: this statement has no subject.
///
/// **Not a section failure.** The pool statement below reads the same
/// document and is untouched, so the body names it rather than leaving
/// the reader to wonder what else broke.
class _NodesUnavailable extends StatelessWidget {
  const _NodesUnavailable();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppL10n.of(context);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: Statement.proseMaxWidth),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              BrandIcon(
                NavSection.network,
                size: AppSizes.titleGlyph,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: AppSpacing.s3),
              Flexible(
                child: Text(
                  l10n.networkNodesUnavailableTitle,
                  style: AppTypography.displaySmall.copyWith(
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s3),
          Text(
            l10n.networkNodesUnavailableBody,
            style: AppTypography.bodyLarge.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
