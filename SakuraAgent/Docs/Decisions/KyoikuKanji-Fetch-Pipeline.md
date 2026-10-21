# Decision: Kyōiku-Kanji-by-Grade Fetch Pipeline

Added so the Japanese-output kanji grade-level restriction (Settings → Japanese Output → Kanji
level) can restrict a reply to a literal, real character list, rather than just telling the model
"use grade N kanji" and trusting its own training-data knowledge of which kanji belong to which
grade.

## Non-blocking by design, visible in the splash checklist

Per explicit instruction, this fetch is "not required to pass startup" but should be "listed in the
startup splash." `StartupCoordinator.fetchKanjiGradeDataIfNeeded()` runs as its own checklist row
(`fetchKanjiGradeData`, dynamically appended the same way the "Pull `<model>`" rows are — not part
of the initial four steps), driven from `SplashScreenView`'s own, second, concurrent `.task` block
alongside the existing blocking `coordinator.start()` task. It never reads or writes `phase`, so a
slow network, a parse failure, or both sources failing outright can never block, delay, or fail
startup — `KanjiGradeLevel.systemPromptInstruction` just falls back to a generic, non-data-driven
instruction ("use kanji taught through grade N") when nothing is cached yet.

Kept the kanji-fetch step out of `InstallStepChecklist`'s initial four-step array specifically so
`checklist.isComplete` keeps meaning "the blocking startup checks all succeeded" for any caller that
only ever calls `start()` (several existing tests do exactly this) — adding it as a fifth up-front
step would have made `isComplete` falsely `false` whenever the concurrent kanji task hadn't resolved
yet, despite startup itself being perfectly ready.

## Two-source fail-safe: configurable primary, fixed fallback, validate before caching

`KyoikuKanjiFetcher` tries a primary source first, falls back to a second, fixed source if the
primary can't be fetched or parsed, and runs either result through `KyoikuKanjiValidator` before
ever caching it — a source that parses to something implausible is discarded exactly like a source
that failed to fetch at all. `KyoikuKanjiCache` only stores validated data, so `fetchAndCacheIfNeeded()`
can never populate the cache with a wrong, overconfident kanji restriction, and it never throws —
callers just get `false`.

**The primary source is user-configurable** (Settings → Japanese Output → "Kanji list source"),
backed by `KyoikuKanjiSourceSettingsStore`, defaulting to MEXT's own curriculum-guideline page
(文部科学省, 第2章 各教科 第1節 国語, `https://www.mext.go.jp/a_menu/shotou/cs/1319951.htm`). The
secondary/fallback source (`kanji-link.com`) is fixed and shown disabled/greyed-out in Settings —
it's only ever meant as a backup for when the configured primary source is unreachable or changes
shape, not something a user should need to point elsewhere. Changing the primary source URL in
Settings calls `KyoikuKanjiCache().clear()` so the new source actually takes effect at the next
launch, rather than silently continuing to serve whatever was cached from the old source
indefinitely (the cache has no expiry otherwise).

## A data-reliability finding, and how it was resolved

When this was first built, two independent checks of "the same" official kyōiku-kanji table
disagreed: a `WebFetch`-mediated read of the MEXT page summarized a 1,006-kanji table
(80/160/200/200/185/181 by grade), while kanji-link.com listed 1,026 (80/160/200/202/193/191).
`WebFetch` returns an AI-summarized read of a page, not raw bytes, so two calls against the same
real source can disagree — a concrete instance of that limitation, not a one-off fluke.

A follow-up web search resolved the discrepancy directly: the current curriculum table (2017
revision, 文部科学省, in full effect since 2020-04-01) is confirmed to be exactly 1,026 kanji
(80/160/200/202/193/191) — the 2017 revision added 25 prefecture-name kanji to grade 4 and moved 32
other kanji between grades, superseding the 1989–2016 table (1,006 kanji, 80/160/200/200/185/181)
that the earlier `WebFetch` summary had evidently surfaced instead. kanji-link.com's listing was
correct all along; the MEXT URL (`.../1319951.htm`) was also already correct — only the earlier
*summarized read* of it was stale. `KyoikuKanjiValidator` now checks against the confirmed exact
official counts (80/160/200/202/193/191, total 1026) with a small ±3-per-grade / ±10-total
tolerance to absorb minor scraping noise (stray punctuation that happens to fall in the CJK
Unicode range, etc.) without accepting a result that's actually wrong — tightened from the original,
deliberately generous ranges once the ground truth was confirmed rather than left as an open
discrepancy.

## Lesson: don't trust a single AI-summarized fetch of a primary source as ground truth

If a parsed result's plausibility is in question, treat it as a research question to resolve (a
direct web search, in this case) rather than permanently widening validation ranges to paper over
an unresolved disagreement between sources.

## Correction: the "1,026, 2017 revision" conclusion above was itself wrong

Investigating a real-world "kanji level download failed" report (the MEXT fetch was consistently
failing `KyoikuKanjiValidator.isPlausible`) led to actually curling the live MEXT page and reading
its own per-grade annotations directly, rather than trusting another summarized account. MEXT's
page states, in plain text, "（NN字）" right after each grade's own kanji list — and it says
80/160/200/200/185/181, total **1,006**, not 1,026. `kanjiapi.dev`'s grade endpoints independently
return the same 1,006-kanji split. The "2017 revision, 1,026 total" story in the section above does
not match any live source found when re-checked and was likely itself a hallucinated/misremembered
research conclusion, not a verified one. `KyoikuKanjiValidator`'s exact counts have been corrected
back to 80/160/200/200/185/181 (1,006 total).

Separately, the real parser had its own bug: the final grade's segment ran from its heading to the
end of the document (there's no "next marker" to stop at), sweeping up footer/script text whose
incidental CJK characters inflated grade 6 from 181 to 261. Fixed by truncating each segment at its
own "（NN字）" annotation when present.

`kanji-link.com` (the fixed secondary source) has also since become a table-of-contents page with
no kanji content of its own on it — it no longer yields any parse result at all. Replaced with
`kanjiapi.dev`'s grade endpoints (`/v1/kanji/grade-{1-6}`), a maintained JSON API rather than an
HTML scrape, as the fallback.
