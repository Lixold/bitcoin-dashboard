import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/time/clock.dart';
import '../../../core/widgets/app_header.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../data/difficulty_provider.dart';
import '../data/hashrate_provider.dart';
import '../data/hashrate_record_provider.dart';
import '../data/mempool_provider.dart';
import '../data/network_health_provider.dart';
import '../domain/network_health_snapshot.dart';
import 'difficulty_statement.dart';
import 'hashrate_record_statement.dart';
import 'hashrate_statement.dart';
import 'mempool_statement.dart';
import 'network_section_states.dart';
import 'network_statement_parts.dart';
import 'nodes_statement.dart';
import 'pools_statement.dart';

/// Network section — six statements: how many full nodes carry the
/// network, how concentrated mining is, how full the mempool is, which way
/// the hashrate went over the last week, how far it is from its all-time
/// high, and when the difficulty next adjusts and which way.
///
/// The mempool, hashrate, hashrate record and difficulty statements below
/// the first two read their own sources on their own cadences (#112, #116,
/// #120, #46). The two hashrate statements sit directly above the
/// difficulty because the hashrate is what moves it: a week of rising
/// hashrate is the reason the next adjustment goes up. The record follows
/// the trend it qualifies.
///
/// **Age, error and loading belong to the section, not to a statement.**
/// Both statements read the same document through the same fetch and the
/// same 26-hour threshold, so a hint carried by each of them would print
/// the same sentence twice, one above the other.
class NetworkScreen extends ConsumerWidget {
  const NetworkScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final healthAsync = ref.watch(networkHealthProvider);

    return SafeArea(
      child: RefreshIndicator(
        onRefresh: () async {
          ref
            ..invalidate(networkHealthProvider)
            ..invalidate(mempoolProvider)
            ..invalidate(hashrateProvider)
            ..invalidate(hashrateRecordProvider)
            ..invalidate(difficultyProvider);
        },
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
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1200),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // No currency pill: this section quotes a count and
                      // shares of hashrate, which no fiat unit applies to.
                      const AppHeader(currency: null),
                      const SizedBox(height: AppSpacing.s6),
                      healthAsync.when(
                        loading: () => const NetworkSectionLoading(),
                        error: (_, _) => NetworkSectionError(
                          onRetry: () => ref.invalidate(networkHealthProvider),
                        ),
                        data: (snapshot) => _SectionBody(snapshot: snapshot),
                      ),
                      // Outside the section's own states on purpose: it
                      // reads mempool.space, not the CDN document, so it
                      // loads and fails on its own (#112).
                      const SizedBox(height: AppSpacing.s7),
                      const MempoolStatement(),
                      // Its own states: mempool.space, the one-month
                      // hashrate window, every five minutes (#116).
                      const SizedBox(height: AppSpacing.s7),
                      const HashrateStatement(),
                      // Directly below the trend: where the hashrate stands
                      // against its all-time high. Its own states — the
                      // whole series, once an hour (#120).
                      const SizedBox(height: AppSpacing.s7),
                      const HashrateRecordStatement(),
                      // Its own states too: mempool.space again, but a
                      // different endpoint on a five-minute cadence (#46).
                      const SizedBox(height: AppSpacing.s7),
                      const DifficultyStatement(),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

// -- Section ----------------------------------------------------------------

/// The section once the document has arrived: the age hint if it is due,
/// then the two statements in the order the reader needs them.
///
/// Nodes first — "can anyone control the network" comes before "who
/// bundles the hashrate". Nothing sits between the age hint and the first
/// figure, so the hint keeps its subject.
class _SectionBody extends ConsumerWidget {
  const _SectionBody({required this.snapshot});

  final NetworkHealthSnapshot snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppL10n.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();

    // Read rather than called directly: staleness is a comparison against
    // now, and a test has to be able to say which now it means.
    final now = ref.watch(clockProvider)();
    final isStale = snapshot.isStaleAt(now);
    final stamp = DateFormat.yMMMd(
      locale,
    ).add_Hm().format(snapshot.fetchedAt.toLocal());

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isStale) ...[
          NetworkNoticePill(
            text: l10n.networkSectionStaleNotice(
              l10n.networkSectionStaleAge(
                now.toUtc().difference(snapshot.fetchedAt).inHours,
              ),
              stamp,
            ),
            color: AppColors.warningFor(theme.brightness),
          ),
          const SizedBox(height: AppSpacing.s6),
        ],
        NodesStatement(snapshot: snapshot, stamp: stamp),
        // 48 px and no divider — the separation the price screen already
        // puts between two statements.
        const SizedBox(height: AppSpacing.s7),
        PoolsStatement(snapshot: snapshot, stamp: stamp, isStale: isStale),
      ],
    );
  }
}
