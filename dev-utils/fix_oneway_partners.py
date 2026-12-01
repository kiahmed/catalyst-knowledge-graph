"""rel 10072 class: `partners_with` edges whose mechanism describes a ONE-WAY role
("Foxconn provides contract manufacturing to OpenAI") → retype to the one-way type with the direction the
mechanism states (Foxconn supplies OpenAI). partners_with is symmetric, so the direction audit never saw these.

    --plan   read-only prod snapshot → candidates (one-way wording in the mechanism) → one LLM call per 25 edges,
             strict schema → guards → printed list (no report files; outcomes are tracked in data/open_items.md)
    --apply  the plan's "apply" items, 5 per save, through the REAL admin write path (tools/robotics-admin
             main._write: generation-pinned pull → apply → push → Firestore + embeddings refresh). Each edge is an
             audited, revertible repoint_edge edit with an `expect` guard. Stops at the first failed batch; a rerun
             resumes (it re-plans; fixed edges are no longer partners_with). Unsure items go to the admin Review queue
             (kind partner_type_unclear) instead.

Guards (plan): verdict "retype" only with confidence ≥ 0.8, a directional type from the allowlist, an actor that is
exactly one of the two endpoints, and both endpoints named in the mechanism. Everything else → review.

Usage (ingest image, prod creds): make fix-oneway-partners [APPLY=1]
"""
from __future__ import annotations

import argparse
import json
import os
import re
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

PLAN = Path(tempfile.gettempdir()) / "oneway_partners.json"   # per-run scratch only — no report files (rule: data/open_items.md)
BATCH = 5
MIN_CONF = 0.8
TYPES = ("supplies", "deploys", "invests_in", "acquires", "built_on", "integrates_with", "pilots")
WHO = "script:fix_oneway_partners"
# integrates_with is a near-partnership ("or vice versa" in the vocab): an integration partnership stays partners_with.
KEEP_TYPES = {"integrates_with"}
# 2026-12-01 hand spot-check of the strong one-way list: wrong entity on the edge (ACE Robotics stored as AMC
# Robotics, "China", "Nature"), generic groups, speculative / past mechanisms, a real co-development → Review queue.
SPOT_CHECK_REVIEW = {289, 2216, 2409, 2527, 3104, 3881, 4408, 5055, 5056, 5057, 6848, 9856}
from src.direction import ONE_WAY  # noqa: E402  (the ingest check uses the same wording test)

PROMPT = """Each edge below is stored as "A partners_with B" (a symmetric partnership). Read its mechanism.
Decide per edge:
- "keep": it really is a two-way partnership / alliance / co-development (both sides contribute), OR the one-way
  role is towards a THIRD party, not between A and B.
- "retype": the mechanism says one of the two does something one-way FOR / TO / IN the other. Then give rel_type
  and actor (the one doing it, exactly as named below):
  supplies = actor provides components, hardware, software, manufacturing or services to the other;
  deploys = actor puts the other's product into production use; pilots = actor trials the other's product;
  invests_in = actor funds / takes equity in the other; acquires = actor buys the other;
  built_on = actor's product is built on the other's platform/model; integrates_with = actor integrates the other's
  product into its own stack.
Be strict: confidence ≥ 0.8 only when the mechanism states the role and its direction explicitly.

EDGES:
{edges}"""


def _pull_readonly(path: str) -> None:
    from src import duckdb_sync  # noqa: PLC0415

    out = duckdb_sync.pull(path)
    if not out.get("pulled"):
        raise SystemExit(f"could not pull the prod DB: {out}")


def plan() -> int:
    import duckdb  # noqa: PLC0415
    from google import genai  # noqa: PLC0415
    from pydantic import BaseModel, Field  # noqa: PLC0415

    from src import story  # noqa: PLC0415
    from src.config import load_config  # noqa: PLC0415
    from src.extract import _gen_config  # noqa: PLC0415
    from src.retry import call_with_retry  # noqa: PLC0415

    cfg = load_config()
    path = os.path.join(tempfile.mkdtemp(), "robotics.duckdb")
    _pull_readonly(path)
    con = duckdb.connect(path, read_only=True)
    rows = con.execute("""SELECT r.rel_id, r.entity_a_id, ea.name, r.entity_b_id, eb.name, coalesce(r.mechanism, ''),
                                 c.entry_id FROM relationships r JOIN catalysts c USING (catalyst_id)
                          JOIN entities ea ON ea.entity_id = r.entity_a_id JOIN entities eb ON eb.entity_id = r.entity_b_id
                          WHERE r.rel_type = 'partners_with' AND r.status IN ('active', 'materialized')
                            AND r.entity_a_id <> r.entity_b_id ORDER BY r.rel_id""").fetchall()
    cands = [r for r in rows if ONE_WAY.search(r[5])]
    aliases = story.load_aliases(con)
    con.close()

    class Verdict(BaseModel):
        rel_id: int
        verdict: str = Field(description='"keep" or "retype"')
        rel_type: str = Field(description=f'"" when keep, else one of {", ".join(TYPES)}')
        actor: str = Field(description='"" when keep, else exactly A or B as named')
        confidence: float = Field(ge=0, le=1)
        reason: str = Field(min_length=3, max_length=240)

    class Verdicts(BaseModel):
        verdicts: list[Verdict]

    client = genai.Client(api_key=cfg.extraction.api_key)
    items = []
    for i in range(0, len(cands), 25):
        chunk = cands[i:i + 25]
        txt = "\n\n".join(f"[{r[0]}] A = {r[2]} | B = {r[4]}\nmechanism: {r[5]}" for r in chunk)
        model = cfg.extraction.model
        resp = call_with_retry(lambda: client.models.generate_content(
            model=model, contents=PROMPT.format(edges=txt),
            config=_gen_config(model, cfg.extraction.direction_thinking_level, temperature=0.0, max_output_tokens=16384,
                               response_mime_type="application/json", response_schema=Verdicts)),
            op="oneway_partners", context={"edges": len(chunk)})
        got = {v.rel_id: v for v in (resp.parsed.verdicts if resp.parsed else [])}
        for rid, a_id, a, b_id, b, mech, entry in chunk:
            v = got.get(rid)
            it = {"rel_id": rid, "entry_id": entry, "a": a, "a_id": a_id, "b": b, "b_id": b_id, "mechanism": mech}
            if v is None:
                items.append({**it, "action": "review", "why": "no LLM answer"})
                continue
            it.update(verdict=v.verdict, rel_type=v.rel_type, actor=v.actor, confidence=v.confidence, reason=v.reason)
            named = story.mentioned(a, mech, aliases) and story.mentioned(b, mech, aliases)
            if v.verdict == "keep" and v.confidence >= MIN_CONF:
                it["action"] = "keep"
            elif v.verdict == "retype" and v.rel_type in KEEP_TYPES:
                it["action"], it["why"] = "keep", "integration partnership — left as partners_with"
            elif rid in SPOT_CHECK_REVIEW:
                it["action"], it["why"] = "review", "hand spot-check: wrong entity / generic / speculative"
            elif (v.verdict == "retype" and v.confidence >= MIN_CONF and v.rel_type in TYPES
                  and v.actor in (a, b) and a != b and named):
                it["action"] = "apply"
                actor_first = v.actor == a
                it["target"] = {"entity_a_id": a_id if actor_first else b_id, "entity_b_id": b_id if actor_first else a_id,
                                "rel_type": v.rel_type}
                it["edge_after"] = f"{v.actor} {v.rel_type} {b if actor_first else a}"
            else:
                it["action"] = "review"
                it["why"] = ("low confidence" if v.confidence < MIN_CONF else "not both ends named in mechanism"
                             if not named else "unusable answer")
            items.append(it)
    PLAN.write_text(json.dumps({"n_live": len(rows), "items": items}, indent=1, ensure_ascii=False) + "\n")
    for i in items:
        if i["action"] != "keep":
            print(f"{i['action']:6} rel {i['rel_id']}: {i['a']} ~ {i['b']}" + (f" → {i['edge_after']}" if i.get("edge_after") else ""))
    print(f"{len(rows)} live partners_with, {len(cands)} with one-way wording → "
          f"apply {sum(i['action'] == 'apply' for i in items)}, keep {sum(i['action'] == 'keep' for i in items)}, "
          f"review {sum(i['action'] == 'review' for i in items)}")
    return 0



def apply(limit: int | None = None) -> int:
    sys.path.insert(0, str(ROOT / "tools" / "robotics-admin"))
    import main  # noqa: PLC0415   (the real admin app: _write, _vocab, _firestore, CFG)

    from src import admin_ops  # noqa: PLC0415
    from src.upstream_dedup import flag_attention  # noqa: PLC0415

    plan()                                   # fresh plan every run: already-fixed edges drop out by themselves
    data = json.loads(PLAN.read_text())
    items = data["items"]
    todo = [i for i in items if i["action"] == "apply" and not i.get("done")][:limit]
    print(f"{len(todo)} to apply, {BATCH} per save")
    for k in range(0, len(todo), BATCH):
        batch = todo[k:k + BATCH]

        def run(con, batch=batch):
            ids, cards = [], set()
            for it in batch:
                t = it["target"]
                cur = admin_ops._edge(con, it["rel_id"])
                if admin_ops._live_twin(con, cur["catalyst_id"], it["rel_id"], t["entity_a_id"], t["rel_type"],
                                        t["entity_b_id"]):
                    # The corrected edge is already on this card: this partners_with row is a redundant restatement.
                    out = admin_ops.apply_edit(con, "set_edge_status", {
                        "rel_id": it["rel_id"], "status": "rejected", "expect": {"status": cur["status"]}},
                        email=WHO, ip=None, vocab=main._vocab())
                    it["outcome"] = "rejected (corrected edge already on the card)"
                else:
                    out = admin_ops.apply_edit(con, "repoint_edge", {
                        "rel_id": it["rel_id"], **t,
                        "expect": {"entity_a_id": it["a_id"], "entity_b_id": it["b_id"], "rel_type": "partners_with"}},
                        email=WHO, ip=None, vocab=main._vocab())
                    it["outcome"] = "retyped"
                ids.append(out["edit_id"])
                cards.update(out["cards"])
            return {"op": "repoint_edge", "edit_id": ",".join(ids), "edit_ids": ids, "cards": sorted(cards)}

        try:
            body, code = main._write(run)
        except Exception as exc:  # noqa: BLE001 — nothing was pushed for this batch
            body, code = {"error": f"{type(exc).__name__}: {exc}"}, 500
        rels = [i["rel_id"] for i in batch]
        if code != 200:
            print(f"!! batch {rels} FAILED ({code}): {body.get('error')} — nothing saved for it; rerun to resume")
            return 1
        for it, eid in zip(batch, body["edit_ids"]):
            it["done"], it["edit_id"] = True, eid
        PLAN.write_text(json.dumps(data, indent=1, ensure_ascii=False) + "\n")
        warn = body.get("firestore_error") or body.get("embed_error")
        print(f"ok {rels} → edits {body['edit_id']}" + (f"  (refresh warning: {warn})" if warn else ""))
        if body.get("firestore_error"):
            print("!! Firestore refresh failed — DB saved; the next ingest re-exports these cards. Stopping to check.")
            return 1
    if limit:
        print("canary run: stopping before the Review-queue step")
        return 0
    fs = main._firestore()
    flagged = sum(flag_attention(fs, f"rel{i['rel_id']}", "partner_type_unclear",
                                 f"“{i['a']} partners_with {i['b']}” — the mechanism reads one-way, but the type / "
                                 f"direction couldn't be settled automatically ({i.get('why')}). Retype it (with the right "
                                 f"direction) or leave it as a partnership. Mechanism: {i['mechanism']}"[:900],
                                 rel_id=i["rel_id"], entry_id=i["entry_id"], category=main.CFG.sector)
                  for i in items if i["action"] == "review")
    print(f"done. review items queued: {flagged}")
    return 0


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--apply", action="store_true")
    ap.add_argument("--limit", type=int, help="apply at most this many edges (canary)")
    a = ap.parse_args()
    raise SystemExit(apply(a.limit) if a.apply else plan())
