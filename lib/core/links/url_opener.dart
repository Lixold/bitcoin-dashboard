import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// Hands one URL to whatever the platform uses to open it.
///
/// A function rather than a class, so a test can put its own in the
/// provider and record the address instead of leaving the platform to it.
typedef UrlOpener = void Function(Uri url);

/// The opener every screen resolves — override it in tests, never call
/// [openInBrowser] from a widget directly.
///
/// It lives in `core/` because the About rows are not its only caller:
/// the news slice opens articles the same way, and a second copy of this
/// would be a second place where the launch mode could drift.
final Provider<UrlOpener> urlOpenerProvider = Provider<UrlOpener>(
  (ref) => openInBrowser,
);

/// Whether [url] is an address this app may hand out at all.
///
/// Only an absolute `https` URL with a host passes. The platform opens a
/// URL in whatever claims its scheme, so `javascript:`, `file:`,
/// `intent:` or a custom scheme from a broken or compromised feed would
/// reach another app on the device rather than a browser. `http` is
/// refused rather than upgraded — the news Worker drops it on the same
/// rule (`isAllowedArticleUrl` in `workers/_shared/news_pipeline.js`), so
/// a link that arrives here as `http` did not come through the pipeline.
bool isAllowedLinkUrl(Uri url) =>
    url.isScheme('https') && url.hasAuthority && url.host.isNotEmpty;

/// Opens [url] in the platform's own browser.
///
/// **Only an address [isAllowedLinkUrl] accepts leaves the app.** Anything
/// else is dropped here without a word: the Worker already refused it, so
/// reaching this line means the payload was not what the pipeline wrote,
/// and there is no screen for that the reader could act on. The About
/// links are `https` by construction (`AppInfo`) and are unaffected.
///
/// **The app makes no request here.** It passes the address out and the
/// browser decides what to do with it, which is why a link target is not
/// a host under CLAUDE.md §1 and does not belong in ADR-0002 — see
/// SECURITY.md.
///
/// **Nothing is awaited and the target is not probed.** Whatever the
/// browser finds at the other end — a moved page, no network, a login
/// wall — is the browser's screen to draw, not ours, so there is no
/// result worth reading and no failure state this app could show that
/// the browser does not show better.
///
/// **The synchronous call is the point.** On the web a new tab opens only
/// while the browser still counts the click as a user gesture, and an
/// `await` before this line ends that gesture: the tab is blocked in
/// silence, with no exception and no `false` to notice. Keep this at the
/// tap handler.
void openInBrowser(Uri url) {
  if (!isAllowedLinkUrl(url)) return;
  unawaited(launchUrl(url, mode: LaunchMode.externalApplication));
}
