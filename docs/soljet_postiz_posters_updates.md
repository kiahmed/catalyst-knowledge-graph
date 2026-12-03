# Poster/imagery updates for soljet-postiz

**Owner:** catalyst-knowledge-graph (this repo, produces card + graph PNGs).
**Consumer:** soljet-postiz (and any other repo that downloads these images
to post). **Status:** living doc, newest entry at top.

## Why this exists

Every render/imagery-affecting change on this side — new image fields, path/
prefix changes, a bug in how an image gets produced or served — is a silent
breaking change for any consumer that caches or re-derives from these images.
soljet-postiz found one the hard way (2026-10-19, see below) by reading this
repo's code after the fact. Instead of that: whenever a change here could
affect a downstream image consumer, add a dated entry at the top of this
file describing what changed and what the consumer needs to do about it.
Consumers should diff against the last entry they've already acted on.

This is a one-way notice board, not a sync protocol — nothing here runs
automatically. A consumer has to actually read it (or be pointed at it).

---

## [2026-12-02] CKG stops storing card + graph PNGs — please draw the CARD image yourself too

**What changes (after the next KG deploy, `make deploy`):**
- The batch render no longer writes `gs://robotics-cards/cards/<id>.png` or `graphs/<id>.png`. On 2026-12-02 both
  folders were MOVED to `_cards/` and `_graphs/` (anything still reading the old paths now gets a 404 — tell us);
  the bucket's 90-day rule deletes the moved copies by ~2026-03-02. Recap images (`recaps/`) are unchanged.
- `https://robotics.arboryx.ai/card-img/<id>.png` and `/graph-img/<id>.png` keep working: they are now DRAWN ON
  DEMAND from live data (same templates as before). A first request takes ~5–10 s (cached after; the CDN keeps it
  for an hour). The share preview (`/card/<id>` og:image) uses the same route.
- Images always show current data — no more stale PNGs after data fixes.

**Consumer action:**
1. Draw the **card** image yourself, as you now do for the graph poster (template: `templates/cards/card.html`,
   data: the card doc). Your graph-poster rollback switch should point at `/graph-img/<id>.png`, not the bucket.
2. If you must fall back to our image, fetch the public URL above (allow ~10 s) — never the bucket path.

**Replies to your 2026-12-02 tickets:** R5 (legend) — the speculative key is already dashed in `graph.html`;
invalidated edges are never drawn on posters; "faded = not in this news" is the background key — no change.
R6 — `#view=graph&q=<company>&tw=30&twx=1` is supported and stays stable. R1 — DONE 2026-12-02: all 1,024 card docs rewritten; 1,021 carry `order`/`via` on every edge (the other 3 have no edges), 167 have an order-3 chain. Event dedup — two certain repeats removed
(ROB-071826-004 → ROB-060426-001, ROB-071426-002 → ROB-062426-001; old links redirect); the general fix is open.

---

## [2026-12-01] Card relationships gain `order` (1/2/3) + `via` — post the best ripple chain, not just the top edge

**Consumer status (soljet-postiz, 2026-12-02):** PARTLY DONE — poster side built: kind `ripple` (picks the order-3 chain, else order-2, else the best edge for unlabelled cards; commit 9c7aa2b, reviewed), OFF by default. Still blocked on this repo: order/via labels cover only ~10% of cards (ticket R1), so most cards still fall back to the best edge.

**What changed (after the next KG deploy, `make deploy`):** every edge in a card doc's `relationships`
(Firestore `CKG-Robotics/catalysts/items/<id>`, and the export JSON) carries:
- `order`: `1` = the story itself (both ends named in the card's news text); `2` = a company hit by the event
  on a named company (A → B); `3` = a company reached only through an order-2 company (B → C); `null` = background
  not connected to any named company.
- `via` (orders 2 and 3 only): the company the impact passes through, so `A —rel→ B` with `via: A` and
  `B —rel→ C` with `via: B` chain into **A → B → C**.
Computed deterministically from the card's own edges (no LLM); `evidence_type` stays the separate "how sure"
signal. Prod today: 1,020 order-1, 7,100 order-2, 532 order-3, 392 background edges; 169 of 1,023 cards have an
order-3 chain. Additive fields only — nothing existing changed or moved; the images are unchanged.

**Why:** the poster posts each card's top-confidence edge, which is almost always the obvious order-1/2 link.
The product's value is the second- and third-order dotted lines readers miss.

**Consumer action (soljet-postiz decides the details):**
1. Pick the chain to post per card: an order-3 edge `B —rel→ C` (`via: B`) plus the order-2 edge that reaches B
   (`A —rel→ B` or `B —rel→ A`, `via: A`). Prefer `evidence_type` web_grounded or direct, then inferred; skip
   `speculative` and `flagged: true`; rank by confidence (and `impact_magnitude` when present).
2. No order-3 chain on the card → post the best order-2 edge (same ranking) — never only the order-1 restatement.
3. Text shape: "A → B → C: <mechanism of the order-3 edge>" with B named as the link, and the card URL.
4. Old card docs (exported before the deploy) have no `order`: fall back to today's behaviour.

---

## [2026-10-27c] Recap cards: one image per company (`kind: entity`), schema 2

**Consumer status (soljet-postiz, 2026-12-02):** DONE — poster matches `kind == "entity"` / `"sector"` cards; one-card recap posts live (soljet-postiz commits 5a8775b, d6a739c; reviewed).

**What changed (after the next KG deploy):**
- `recap.schema` = 2. Cards are `kind: "entity"` (one per company — the
  "how much is confirmed" bar is now a panel ON that company's image, under
  `confirmation`) or `kind: "sector"`. The old separate `grounding` cards are
  gone; ids are `entity-<slug>` / `sector-<rel>`.
- Coverage: up to **5** company cards (top 5 chokepoint insights), so digest
  picks past the top 2 (e.g. HD Hyundai, 2026-10-27) have an image.
- `hedged: true` = fewer than 40% of the company's links are reported/cited;
  the verdict says "may be". Keep that wording.
- Images now use the site's light theme (match the Recap tab).
- This week's archive (2026-W44) is upgraded to schema 2 once on the next
  export; new images are rendered under the new ids.

**Consumer action:** match chokepoint rows to `kind == "entity"` cards (was
`mix`) and velocity rows to `kind == "sector"` (was `concentration`). Full
guide: `soljet-postiz/docs/robotics.md` → "Weekly recap".

---

## [2026-10-27b] Card relationships gain `in_story`; posters fade background links

**Consumer status (soljet-postiz, 2026-12-02):** PENDING (optional) — `in_story` is not used yet; planned: prefer `in_story` edges in the mini-graph text.

**What changed (after the next KG deploy):** every card doc's
`relationships[]` and `entities[]` carry `in_story` (true = named in the
card's own news text), and the card has `story_names_entities` (false =
market/sector news naming no company). Graph posters fade background links
and say so in the legend; ~440 posters are re-rendered in place (graphs/ is
overwrite-in-place, as before).

**Consumer action:** none required. If you build text from a card's
relationships (e.g. "who's involved"), prefer `in_story == true` ones — the
rest is the extractor's background research, still valid but not this news.

---

## [2026-10-27] SHIPPED — 465 edgeless graph posters re-rendered (cards ROB-03xx → mid-Aug)

**Consumer status (soljet-postiz, 2026-12-02):** DONE — nothing needed; graph bytes are read pinned to the GCS generation (f3c8a90, 019cd34). 465 re-renders confirmed.

**What changed here:** every `graphs/<card_id>.png` last written in 2026-09
(cards from March to ROB-081826, i.e. outside the 10-19 backfill) was drawn
without edges and has been overwritten in place with the correct render.
Example: `ROB-031426-006` (posted to LinkedIn 10-26 with 0 edges) now shows 5.

**Consumer action:** none if graph images are fetched pinned to the GCS
object generation (per soljet-postiz, they now are). No container restart
needed. Already-published posts keep the old image. If any cache is still
keyed by URL alone, purge `graph_og_*` entries for these cards.

---

## [2026-10-26b] BUILT, NOT YET DEPLOYED — weekly recap chart cards (§2.9b)

**Consumer status (soljet-postiz, 2026-12-02):** DONE — consumer built and live: verdict opens the post, row hashtags unioned, chart image attached (05a510c, 5a8775b, d6a739c; reviewed). Card kinds superseded by 10-27c.

**Heads-up, no action until a "shipped" entry follows.** Two things change once deployed:
1. **Entity insight headlines change wording** (correctness fix): mixed-type
   counts now read `"HD Hyundai: 16 new connections in 30 days (9.6x prior
   90-day rate), led by 9 partnerships"` instead of labelling all 16 as
   partnerships. Single-type entities read as before. New fields on chokepoint
   insights: `top_rel`, `top_rel_count`. If the composer parses the headline,
   switch to these fields.
2. **`recap` block** on `CKG-<sector>/graph/sectors/<sector>`:
   `{week, as_of, window_days, baseline_days, groups, cards:[{id, kind, entity|rel_type,
   insight_headline, title, verdict, big, sub, sentence, data}]}`. `verdict` is the
   ≤10-word takeaway — use it as the post's opening line next to the image.
3. **Hashtags are generated here — don't guess them.**
   - every `graph_insights[]` row gets `hashtags` (entity, its topic, sector;
     sector trends: topic + sector). The digest should union the `hashtags` of
     exactly the rows it posts (after your 21-day skip), in row order, deduped;
   - `recap.hashtags` = a ready-made digest default (named entities + trend
     topic + sector);
   - every recap card has its own `hashtags` for when its image is posted.
   All are priority-ordered and capped at 6 — take a prefix to fit the channel.
4. **Matching a card to what you post:** cards carry `entity` (mix/grounding)
   or `rel_type` (concentration); pick the card whose `entity` is the row you
   chose, image = `recaps/<sector>/<week>/<card.id>.png`. Images at
   `gs://robotics-cards/recaps/<sector>/<week>/<card.id>.png` — week-keyed,
   write-once, safe to cache. Post `cards[0]` (one image per post); the rest
   are the full set.

---

## [2026-10-26] PROPOSAL (no action required yet) — weekly recap gets comparison charts + a canonical page

**Consumer status (soljet-postiz, 2026-12-02):** DONE — superseded by the shipped recap (10-26b / 10-27c).

**What changed here:** nothing built. Analysis only: `technical_spec.md` §2.9b.

**Context for the consumer:** soljet-postiz now posts the Monday sector digest
(`graph_insights[]`, LinkedIn + X) as **text only** — no image and the link is
the bare site root, because there is no single card to point at. §2.9b proposes
what would replace that if built here: three comparison charts (relationship-
mix shift per named entity, dependency/supplier concentration, evidence
grounding) and a canonical `/recap/<YYYY-Www>` page.

**If/when it ships, the consumer-facing contract will be:**
- a `recap` block on `CKG-<sector>/graph/sectors/<sector>`, keyed to the same
  week and entities as the picked insights;
- images at `gs://<bucket>/recaps/<sector>/<YYYY-Www>/<kind>.png` — **week-keyed
  and write-once** (safe to cache on the URL; unlike `graphs/<card_id>.png`);
- a deep link `/recap/<YYYY-Www>` for the post.

**Consumer action today:** none. The digest keeps working text-only. Do not
build against §2.9b until an entry here says it has shipped.

---

## [2026-10-19] Graph poster images can be served stale by caching consumers — no cache-buster on the graph PNG URL

**Consumer status (soljet-postiz, 2026-12-02):** DONE — fixed on the poster side: `_og_graph_image` reads bytes pinned to the GCS generation (f3c8a90, 019cd34; reviewed).

**What changed here:** nothing new — this documents an existing contract gap
just discovered via a real incident (`ROB-101726-005` posted to social with
an old, edge-less graph render while the live site/direct link showed the
correct one).

**Root cause (confirmed by reading soljet-postiz's own code, not a guess):**
`tools/robotics-render/main.py` serves graph posters at a **stable path per
card_id** — `gs://<bucket>/graphs/<card_id>.png` — and re-renders/overwrites
that same object in place (`overwrite=True`) whenever a graph gets
re-rendered (bug fixes, backfills, edge-data corrections, etc.). There is
**no generation marker, no `?g=` cache-buster, no ETag** on the URL itself.

soljet-postiz's `src/lib/imagery.py::_og_graph_image` downloads that URL and
caches the bytes locally keyed by `hash(url)` — and since the URL never
changes, **it never re-downloads**, even after this repo overwrites the GCS
object with a corrected image. Compare `_og_card_image` in the same file,
which deliberately reads the deep-link page's live `og:image` tag (which
*does* carry a `?g=<generation>` buster) specifically so "a regenerated card
re-downloads automatically" — the graph path never got the same treatment.

**Required fix (soljet-postiz side, not done yet):** give `_og_graph_image`
the same cache-busting the card path already has. Concretely: key the local
cache (and ideally the fetch) off something that changes when the GCS object
changes — the blob's `generation` number or `updated` timestamp (one
`bucket.get_blob()` call away, same libs already in use via
`google-cloud-storage`), not a hash of the static URL. Until that lands,
**any** re-render of **any** graph poster can be served stale to an unknown
number of future posts, not just this one card.

**Immediate mitigation (no code change, but temporary and manual):**
Restarting/retriggering the poster container is **not sufficient on its
own** — check first whether `data/imagery_cache/` is a bind mount to host
disk (self-hosted cron path, `docker-compose.yaml`: `volumes: - .:/app`) or
genuinely ephemeral container storage (GCP Cloud Run path). On the bind-
mount path the cache survives restarts and must be cleared by deleting the
stale `graph_og_*.png` files directly; only a fresh Cloud Run revision
(ephemeral local disk) clears it by restarting alone, and only until that
instance gets reused long enough to re-accumulate stale entries the same
way. Treat a restart as "might help today," not as the fix.

**Affected card(s) confirmed so far:** `ROB-101726-005`. Any other card
whose graph was re-rendered after soljet-postiz had already cached its
first graph image is suspect — there's no way to tell from this side which
those are; soljet-postiz would need to cross-check its cache file mtimes
against this repo's GCS object generations.
