# Analysis Rubric — fb-ad-synthesis Stage 3

This defines exactly what to look for per ad and the shape of the final report.
Read `_analysis/manifest.json` first, then for each ad open its frames (in order)
and transcript before judging it.

## Your use case — CUSTOMIZE THIS FIRST (edit once, then keep)

This block steers the entire analysis. It ships with `[placeholders]` on
purpose: the person setting this up fills it in for their own situation, with
Claude's help, before the first real run.

- **Who I am / what I sell:** [e.g. a DTC men's skincare brand]
- **Who I make videos for + platform:** [e.g. short-form TikTok/Reels, women 18–34]
- **What I want from each run:** [e.g. phone-shootable hook ideas I can film this week]
- **Angles to lean into / avoid:** [e.g. routine + visible results; avoid discount-led]
- **My constraints:** [e.g. solo creator, talking-head only, no studio]

> **Claude — first-run check:** if any `[placeholder]` above is still unfilled
> when this skill runs, STOP before analyzing. Ask the user the questions needed
> to fill this in, edit this block with their answers, and confirm it reads right.
> This is meant to be a short back-and-forth so the skill fits their use case.
> Once it's filled in, weight every observation, top-performer call, and idea in
> the report toward this use case — the report should read as if written for this
> exact person, not as a generic ad teardown.

## Per-ad read

Go ad by ad in `manifest.json` (already sorted best-performer first). For each:

1. **Open every frame** in `frames` in numeric order. Frames are scene-change
   keyframes, so the sequence shows the ad's actual pacing: frame_00 is the hook,
   the rest are cuts/scenes through to the end card.
2. **Read on-screen text directly from the frames.** Do not assume — read what is
   actually rendered. This is the real creative copy for visual ads.
3. **Read the transcript** if present. Judge whether it is a voiceover (a person
   selling) or song lyrics / background vocals (treat lyrics as mood, not message).
   An ad with no transcript is on-screen-text + music — note that as a format.
4. **Read the metadata copy** (`copy`, `title`, `caption`, `ctaText`).

Then characterize the ad on these axes:

| Axis | What to capture |
|---|---|
| Hook | What the first 1–2 frames do to stop the scroll (face, motion, text, product) |
| Pacing | Fast-cut vs slow; how many distinct scenes; where the product first appears |
| On-screen text | The actual words shown, and their role (hook line, feature, CTA) |
| Format | UGC / studio / lifestyle / product-on-white / text-over-music / talking-head |
| Messaging angle | The core promise (status, transformation, convenience, price, identity) |
| CTA | The button + how hard the close is |

## Performance signal

Rank by `perf_score` (= `longevity_days`) with `collationCount` as a tiebreaker.
The reasoning: spend/reach are hidden for commercial brands, so an ad that has
run longer and spawned more variants is the brand's revealed bet. Call these
"likely top performers" — never state spend you do not have.

## Output file

Write `pattern-report-<YYYY-MM-DD>.md` into the run folder (not `_analysis/`),
using today's date. Two sections:

### Section 1 — Pattern Report

- **Likely top performers** — the 2–3 highest `perf_score` ads, each one line:
  what it is + why it is probably working.
- **Hooks that repeat** — hook patterns seen across the folder.
- **Formats** — which creative formats dominate.
- **Pacing** — common pacing/structure (e.g. hook → 3 fast cuts → end card).
- **Messaging angles** — the recurring promises.
- **CTAs** — the buttons and closing style used.

Ground every claim in specific ads (cite the adId).

### Section 2 — Ranked Idea Backlog

A ranked list of new video idea seeds. Each seed:

- **Based on:** the working pattern it draws from (cite the ad/pattern)
- **New angle:** how this idea is different, not a copy
- **Hook:** a concrete opening shot or line
- **Format & pacing:** how to shoot it
- **Why it could win:** one line of reasoning

Rank seeds by how strongly the evidence in this folder supports them. Be honest
when the sample is small — with only a few ads, frame the backlog as hypotheses
to test, not certainties.
