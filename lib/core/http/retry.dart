/// The retry callback for a provider that declines Riverpod's retries.
///
/// Riverpod 3 retries a failed provider by default — ten attempts with
/// exponential backoff, which holds the provider on `AsyncLoading` for
/// roughly 38 seconds and spends eleven requests getting there. CLAUDE.md
/// §2 asks every provider to state its cadence or decline one; passing
/// `retry: neverRetry` declines it. Returning `null` from the callback
/// declines every attempt.
///
/// Why a given provider declines is that provider's business and stays in
/// its own documentation; this is only the one spelling of "no".
Duration? neverRetry(int retryCount, Object error) => null;
