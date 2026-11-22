---
name: review
description: Review a Bitcoin Dashboard change against the product values and the Definition of Done before it is merged. Use before opening a PR, when a review is requested, or when reviewing an open PR. Checks privacy invariants, placeholder-free UI, i18n completeness, test coverage and documentation.
---

# Slice review

Review the diff, not the intention. Report findings as a short list, most severe first,
each with file and line. If nothing is wrong, say so in one line — do not invent
findings.

## 1. Product values (blocking)

- No new network host beyond the allowlist in `PRIVACY.md`; a host the diff adds has its
  row there and its entry in ADR-0002 (`docs/adr/`) in the same PR.
- No analytics, telemetry, crash-reporting or advertising dependency added to
  `pubspec.yaml` / `pubspec.lock` or to `workers/package.json`.
- No new persistence beyond the local settings box; nothing user-specific leaves the
  device.
- No identifier that could correlate a user across requests.

A finding here blocks the merge regardless of everything else.

The `Privacy Gate` check (`tools/privacy-gate/`) catches the first three mechanically, and
only by what it can see: a host assembled at runtime, a package with an innocent name, or
a write through an API it does not list passes it. Read the diff for those; a green gate is
not this section's verdict. A diff that edits the gate itself — a blocklist entry removed,
a `PACKAGE_EXCEPTIONS` entry added — is reviewed as a change to these values.

## 2. Definition of Done (blocking)

- Provider covers loading, error and data.
- UI shows real data — no `—`, no mock list, no hardcoded chart points, no
  `TODO`/`FIXME` in the shipped path.
- Every figure sits inside a Statement with its insight sentence — no bare numbers.
  A screen of bare metric cards is a rejection: list the figures that carry no sentence
  and block the merge. This check fails on its own — a diff that is otherwise clean does
  not pass it.
- Every user-visible string is in both ARB files; no hardcoded strings in widgets.
- Insight-sentence categories are translation keys, not hard-coded copy.
- Tests added with the change: unit tests for pure logic, widget test with provider
  overrides for the three states.
- Docs updated in the same PR when a decision or a documented behaviour changed.
- Acceptance names a target that could have shown the change (`CLAUDE.md` §10). Read
  the target the PR claims against the diff. If the change falls on the
  platform-dependent side of §10 and the claimed target is Chrome, reject the
  acceptance: the change is deferred, not accepted, and the PR has to say so and name
  the target it is waiting for. A deferral recorded that way passes — an unavailable
  target is not a defect. A claim the target could not support blocks the merge. This
  check fails on its own — a diff that is otherwise clean does not pass it.
- PR body states the Statement the slice makes and the evidence behind it, closes the
  issue, and fills *Decisions taken*, *Deviations*, *Review* and *Follow-ups* ("None" is an
  answer; an empty section is not). Where *Review* lists a nit as left, the reason is
  there.

## 3. Consistency

- English throughout: identifiers, comments, commit messages, PR body.
- Conventional Commits.
- Architecture invariants from `CLAUDE.md` section 9 respected; no reintroduced VPS,
  cron-for-data or per-worker duplication of `workers/_shared/`.
- Shared worker logic changed in `_shared/`, not copied into a worker.

## 4. Craft

- Error paths produce a usable state, not a silent empty widget.
- Polling intervals and backoff match the documented provider behaviour.
- No widget rebuild triggered by a provider that should be scoped narrower.

## Output

Findings first, then a one-line verdict: `ready to merge` or `blocked: <reason>`.
