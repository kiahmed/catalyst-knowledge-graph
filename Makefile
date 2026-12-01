# Catalyst knowledge-graph — developer commands (Robotics module).
# Most commands wrap `docker compose` + `curl` for the tool HTTP endpoints.

.PHONY: help setup doctor up down logs ps ps-short open-items test-ui layers-heal fix-oneway-partners \
        ingest ingest-dry ingest-prod export watermark check-log firestore-ping \
        reextract backtest \
        render render-batch render-status \
        handles handles-lookup handles-unresolved handles-set reaudit search-budget \
        db db-query \
        frontend open \
        deploy deploy-preflight deploy-frontend seed-product rules-test ship worktree-clean firebase-sa link-domain firestore-sync \
        nuke prune test fmt

SHELL := /bin/bash

# Load .env if it exists. `-include` = don't error if missing (so `help`
# and `doctor` still work on a fresh clone). `export` makes vars visible
# to recipe commands.
-include .env
export

# Port fallbacks — mirror the ${VAR:-default} defaults in docker-compose.yml
# so `make ingest` works even before .env is created.
INGEST_PORT   ?= 8080
RENDER_PORT   ?= 8081
HANDLE_PORT   ?= 8083
FRONTEND_PORT ?= 8000
MIN_DOCKER_MEM_MB ?= 4096

# Help colors: targets light blue, parameters orange.
HB := \033[94m
HO := \033[38;5;208m
HR := \033[0m

help:
	@echo "Catalyst knowledge-graph — Makefile"
	@echo ""
	@echo "Setup & runtime"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "setup" "" "Build images + initialize DuckDB"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "doctor" "" "Preflight: docker memory, ports, .env, creds"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "up" "" "Start all services"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "down" "" "Stop services (keep volume)"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "logs" "SERVICE=name" "Tail logs for a service (default: all)"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "ps" "" "List running services (full table)"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "ps-short" "" "List services: name, status, host port only"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "nuke" "" "Stop + wipe volumes (full reset)"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "prune" "" "Reclaim disk: dangling images + build cache"
	@echo ""
	@echo "Pipeline triggers"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "firestore-ping" "" "Read 1 finding from Arboryx Firestore (verifies auth)"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "ingest-render-status" "" "Pipeline number map: ingest/export/Firestore + render"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "check-log" "" "Sanity-check upstream Arboryx data (dups, order, shape)"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "watermark" "" "Show last-processed date + entry_id"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "ingest" "[LIMIT=N]" "Real run (bounded if LIMIT). Always re-exports cards.json"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "ingest-dry" "" "Preview ingest (reads, no writes, no export)"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "ingest-prod" "" "Trigger the PROD pipeline now (cloud owns ingest since 07-28)"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "open-items" "" "Rebuild data/open_items.md (cleanup A-D + hand-kept work items E)"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "layers-heal" "[APPLY=1]" "Layer healing: open_items section D; APPLY runs the AI job (§2.9c)"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "export" "" "Re-export cards.json from current DuckDB (no ingest)"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "reextract" "ID=... [IDS=a,b] [WRITE=1] [PV=v2]" "Re-extract one or many entries"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "backtest" "[LIMIT=N] [IDS=a,b,c]" "Dump extractor output to JSONL"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "render" "CARD_ID=ROB-..." "Render one card"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "render-batch" "[LIMIT=N] [FROM=ROB-...] [FORCE=1]" "Render PNGs (no args = all unrendered)"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "render-status" "" "Count catalysts vs rendered PNGs; show backlog"
	@echo ""
	@echo "Social handles"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "handles" "[LIMIT=N]" "Resolve handles for entities missing them (verify-or-abstain)"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "handles-lookup" "ENTITIES='A,B'" "Look up (and resolve) handles for names"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "handles-unresolved" "" "Report unresolved entity/channel pairs + reasons"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "handles-set" "ENTITY='...' SET='x:@a,linkedin:@b'" "Manually set handles (human wins)"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "reaudit" "[MAXCONF=0.9] [CHANNELS] [ENTITIES='a; b'] [LIMIT] [FORCE=1]" "Re-verify cached handles; resumable"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "search-budget" "" "Searches left per provider until next credit refill"
	@echo ""
	@echo "DB + frontend"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "db" "" "Open DuckDB CLI"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "db-query" "Q='...'" "Run a one-off query"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "frontend" "" "Open http://localhost:8000"
	@echo ""
	@echo "Prod deploy  (see DEPLOYMENT.md — reads .env.prod)"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "deploy" "" "Build + push images/source + terraform apply (preflight first)"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "deploy-preflight" "" "Verify gcloud auth + IAM admin + .env.prod"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "firestore-sync" "" "RETIRED: cloud owns Firestore (needs ALLOW_LOCAL_FIRESTORE_SYNC=1)"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "deploy-frontend" "" "Deploy frontend/ to Firebase Hosting"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "seed-product" "[DRY=1]" "Create config/products/items/<sector> (also runs in deploy-frontend)"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "rules-test" "" "Firestore rules vs emulator (Docker; no deploy)"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "ship" "m=\"msg\" (if dirty)" "Commit + push branch + open PR (never pushes main)"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "worktree-clean" "<name|ship/..> [FORCE=1]" "Remove MERGED worktree/branch: dir + local + remote"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "firebase-sa" "" "One-time: create Firebase deploy SA + key"
	@printf "  $(HB)%-20s$(HR)$(HO)%-36s$(HR)%s\n" "link-domain" "" "One-time: link Hosting to CUSTOM_DOMAIN via Cloudflare"

# ── Setup & runtime ────────────────────────────────────────────────

setup:
	@test -f .env || (echo "!! .env missing — cp .env.example .env and fill in" && exit 1)
	docker compose build
	docker compose up -d duckdb
	@echo "DuckDB initialized at robotics-data volume."

# Preflight: verify the local host can actually run the stack.
# Run BEFORE `make up` or `make ingest-dry`. Exits non-zero if any
# check fails, so CI can gate on it.
doctor:
	@bash -euo pipefail -c '\
	fail=0; \
	row() { printf "  %-32s %s\n" "$$1" "$$2"; }; \
	echo "Catalyst knowledge-graph preflight"; echo ""; \
	echo "── Docker ─────────────────────────────────────────────"; \
	if docker info >/dev/null 2>&1; then \
	  row "daemon reachable" "OK"; \
	  mem_bytes=$$(docker info --format "{{.MemTotal}}" 2>/dev/null || echo 0); \
	  mem_mb=$$(( mem_bytes / 1024 / 1024 )); \
	  min=$(MIN_DOCKER_MEM_MB); \
	  if [ "$$mem_mb" -ge "$$min" ]; then \
	    row "memory ($${mem_mb} MiB / $${min} min)" "OK"; \
	  else \
	    row "memory ($${mem_mb} MiB / $${min} min)" "FAIL — raise Docker Desktop memory"; fail=1; \
	  fi; \
	else \
	  row "daemon reachable" "FAIL — is Docker running?"; fail=1; \
	fi; \
	echo ""; echo "── Host ports ─────────────────────────────────────────"; \
	for entry in "INGEST:$(INGEST_PORT)" "RENDER:$(RENDER_PORT)" "FRONTEND:$(FRONTEND_PORT)"; do \
	  name=$${entry%%:*}; port=$${entry##*:}; \
	  if (echo > /dev/tcp/127.0.0.1/$$port) >/dev/null 2>&1; then \
	    row "$$name ($$port)" "FAIL — in use, override $${name}_PORT in .env"; fail=1; \
	  else \
	    row "$$name ($$port)" "free"; \
	  fi; \
	done; \
	echo ""; echo "── Config ─────────────────────────────────────────────"; \
	if [ -f .env ]; then row ".env present" "OK"; else row ".env present" "FAIL — cp .env.example .env"; fail=1; fi; \
	if [ -n "$${GEMINI_API_KEY:-}" ]; then row "GEMINI_API_KEY set" "OK"; else row "GEMINI_API_KEY set" "FAIL"; fail=1; fi; \
	if [ -n "$${GOOGLE_APPLICATION_CREDENTIALS:-}" ] && [ -r "$${GOOGLE_APPLICATION_CREDENTIALS}" ]; then \
	  row "GOOGLE_APPLICATION_CREDENTIALS" "OK"; \
	else \
	  row "GOOGLE_APPLICATION_CREDENTIALS" "FAIL — run: gcloud auth application-default login"; fail=1; \
	fi; \
	echo ""; \
	if [ "$$fail" -eq 0 ]; then echo "All checks passed. Safe to run: make up"; else echo "$$fail check(s) failed. Fix above then re-run."; exit 1; fi'

up:
	docker compose up -d

down:
	docker compose down

logs:
	docker compose logs -f $(SERVICE)

ps:
	docker compose ps

ps-short:
	@docker compose ps --format "table {{.Service}}\t{{.Status}}\t{{.Publishers}}"

nuke:
	docker compose down -v
	@echo "All volumes wiped."

# Reclaim disk after repeated `make setup` rebuilds. Removes:
#   - dangling images (old `robotics-ingest:latest` layers replaced by a rebuild)
#   - unused build cache layers
# Safe: leaves running containers, tagged-and-in-use images, and other
# projects' images untouched.
prune:
	@echo "Pruning dangling images + unused build cache..."
	docker image prune -f
	docker builder prune -f
	@echo "Done."

# ── Pipeline triggers ──────────────────────────────────────────────

ingest:
	@if [ -n "$(LIMIT)" ]; then \
		body='{"sector":"$(SECTOR)","limit":$(LIMIT)}'; \
	else \
		body='{"sector":"$(SECTOR)"}'; \
	fi; \
	echo "── live progress (extract_start / extract_ok per entry) ─────"; \
	docker compose logs -f --since 0s robotics-ingest 2>&1 \
		| grep --line-buffered -E "extract_start entry_id|extract_ok entry_id|extract_fail entry_id|run_summary" \
		| sed -E 's/.*\| //' & \
	tail_pid=$$!; \
	trap "kill $$tail_pid 2>/dev/null || true" EXIT INT TERM; \
	curl -fsS -X POST http://localhost:$(INGEST_PORT) \
		-H "Content-Type: application/json" \
		-d "$$body" | jq .; \
	echo "── handles sweep for new entities (bounded, budget-guarded) ──"; \
	curl -fsS --max-time 500 -X POST http://localhost:$(HANDLE_PORT)/ \
		-H "Content-Type: application/json" \
		-d '{"sweep":true,"limit":25}' | jq . \
		|| echo "!! handles sweep skipped (resolver down or out of budget) — run: make handles"; \
	echo "── re-export so new handles land on cards ────────────────────"; \
	$(MAKE) --no-print-directory export >/dev/null && echo "export ok" \
		|| echo "!! export failed — run: make export"

# Trigger the PROD pipeline on demand (same run as the daily 06:00 UTC
# cycle: ingest → handles sweep → export → Firestore → render fan-out).
# The GCS DuckDB is authoritative since the 2026-07-28 cloud handover —
# use this instead of local `make ingest`. Auth: ADC (application-default).
ingest-prod:
	@TOKEN=$$(gcloud auth application-default print-access-token 2>/dev/null) || \
		{ echo "!! ADC expired — run: gcloud auth application-default login"; exit 1; }; \
	start=$$(date -u +%Y-%m-%dT%H:%M:%SZ); \
	curl -fsS -X POST "https://cloudscheduler.googleapis.com/v1/projects/$${GCP_PROJECT:?set GCP_PROJECT}/locations/us-central1/jobs/robotics-ingest-daily:run" \
		-H "Authorization: Bearer $$TOKEN" -H "Content-Type: application/json" -d '{}' >/dev/null \
		&& echo "prod run triggered — polling (ingest takes 2-6 min)..."; \
	for i in $$(seq 1 24); do \
		sleep 30; \
		TOKEN=$$(gcloud auth application-default print-access-token 2>/dev/null); \
		res=$$(curl -sS -X POST "https://logging.googleapis.com/v2/entries:list" \
			-H "Authorization: Bearer $$TOKEN" -H "Content-Type: application/json" \
			-d "{\"resourceNames\":[\"projects/$${GCP_PROJECT:?set GCP_PROJECT}\"],\"filter\":\"log_name=\\\"projects/$${GCP_PROJECT:?set GCP_PROJECT}/logs/run.googleapis.com%2Frequests\\\" AND resource.labels.service_name=\\\"robotics-ingest\\\" AND timestamp>=\\\"$$start\\\"\",\"pageSize\":1}" \
			| python3 -c 'import json,sys; e=(json.load(sys.stdin).get("entries") or [{}])[0].get("httpRequest",{}); print(e.get("status",""), e.get("latency",""))'); \
		code=$$(echo $$res | cut -d" " -f1); \
		if [ -n "$$code" ]; then \
			echo "prod run finished: HTTP $$res"; \
			[ "$$code" = "200" ] || { echo "!! non-200 — check logs"; exit 1; }; \
			break; \
		fi; \
		echo "  ...still running ($$((i*30))s)"; \
	done

# Layer healing (technical_spec.md §2.9c part 3). Default = dry run: rebuilds the ONE cleanup file
# (data/open_items.md, section D = doubtful / no-role companies), read-only, no LLM. APPLY=1 runs
# the paused robotics-layers-heal scheduler job (resume → run → pause): the ingest function asks the LLM
# about up to 200 candidates, pushes the DB (generation-guarded), then exports the overrides.
# (Two recipe lines on purpose: GNU make runs any line containing $(MAKE) even under `make -n`, so
# the APPLY branch must never share a line with it.)
layers-heal:
	@[ -n "$(APPLY)" ] || $(MAKE) --no-print-directory open-items
	@if [ -n "$(APPLY)" ]; then \
	  TOKEN=$$(gcloud auth application-default print-access-token 2>/dev/null) || \
	    { echo "!! ADC expired — run: gcloud auth application-default login"; exit 1; }; \
	  job="https://cloudscheduler.googleapis.com/v1/projects/$${GCP_PROJECT:?set GCP_PROJECT}/locations/us-central1/jobs/robotics-layers-heal"; \
	  curl -fsS "$$job" -H "Authorization: Bearer $$TOKEN" >/dev/null 2>&1 || \
	    { echo "!! robotics-layers-heal not found — apply the Terraform first (make deploy). Nothing was run."; exit 1; }; \
	  curl -fsS -X POST "$$job:resume" -H "Authorization: Bearer $$TOKEN" -H "Content-Type: application/json" -d '{}' >/dev/null && \
	  curl -fsS -X POST "$$job:run" -H "Authorization: Bearer $$TOKEN" -H "Content-Type: application/json" -d '{}' >/dev/null; rc=$$?; \
	  paused=""; for i in 1 2 3; do \
	    TOKEN=$$(gcloud auth application-default print-access-token 2>/dev/null); \
	    curl -fsS -X POST "$$job:pause" -H "Authorization: Bearer $$TOKEN" -H "Content-Type: application/json" -d '{}' >/dev/null \
	      && state=$$(curl -fsS "$$job" -H "Authorization: Bearer $$TOKEN" | python3 -c 'import json,sys; print(json.load(sys.stdin).get("state",""))') \
	      && [ "$$state" = "PAUSED" ] && { paused=1; break; }; \
	    sleep 5; \
	  done; \
	  [ -n "$$paused" ] || { echo "!! robotics-layers-heal is NOT paused — it would fire on its own schedule. Pause it now:"; \
	    echo "   gcloud scheduler jobs pause robotics-layers-heal --location us-central1"; exit 2; }; \
	  [ $$rc -eq 0 ] && echo "layers-heal triggered (job verified PAUSED again) — result in the robotics-ingest logs: layers_heal_done" \
	    || { echo "!! could not run robotics-layers-heal (terraform applied?) — job verified PAUSED"; exit 1; }; \
	fi

ingest-dry:
	@curl -fsS -X POST http://localhost:$(INGEST_PORT) \
		-H "Content-Type: application/json" \
		-d '{"sector":"$(SECTOR)","dry_run":true}' | jq .

# Re-run export_cards() against the current DuckDB state. No ingest, no LLM,
# no Firestore write. Useful when:
#   - ingest crashed after writing some catalysts but before the export step
#   - you changed src/export.py and want cards.json regenerated without
#     burning new LLM calls
#   - the cards.json file got deleted (e.g. after `make nuke`) but DuckDB
#     state is still intact from a backup
export:
	@docker compose exec robotics-ingest python -c "import json; from src.config import load_config; from src.export import export_cards; print(json.dumps(export_cards(load_config()), indent=2, default=str))"

# Show the current ingest cursor (what was last processed).
watermark:
	@docker compose exec -T duckdb duckdb /data/robotics.duckdb -readonly \
		"SELECT sector, last_processed_date, last_processed_entry_id, last_processed_at FROM ingestion_meta;" 2>/dev/null \
		|| echo "  DuckDB is locked (ingest/sweep running) — try again in a minute."

# Full pipeline number map: upstream findings vs ingested vs exported vs
# Firestore, plus render stats (local/bucket PNGs, poster vs old format,
# md5 sync state). Cloud rows need GOOGLE_APPLICATION_CREDENTIALS.
ingest-render-status:
	@python3 dev-utils/pipeline_status.py

# Connectivity probe: read 1 doc from Arboryx Firestore and print its
# entry_id. Exit non-zero on auth/permission/database-name failures so
# you catch them before burning an LLM call on `make ingest`.
firestore-ping:
	@docker compose exec robotics-ingest python -c "\
import os; \
from google.cloud import firestore; \
from google.cloud.firestore_v1.base_query import FieldFilter; \
db = os.environ.get('FIRESTORE_DATABASE', '(default)'); \
kw = {'project': os.environ['GCP_PROJECT']}; \
kw['database'] = db if db != '(default)' else kw.get('database', None); \
kw = {k: v for k, v in kw.items() if v is not None}; \
client = firestore.Client(**kw); \
col = os.environ.get('FIRESTORE_COLLECTION', 'findings'); \
sector = os.environ.get('SECTOR', 'Robotics'); \
docs = list(client.collection(col).where(filter=FieldFilter('category','==',sector)).order_by('timestamp').limit(1).stream()); \
print(f'OK: project={kw[\"project\"]} db={db} col={col} sector={sector}'); \
print(f'first_entry_id={docs[0].to_dict().get(\"entry_id\") if docs else \"<empty>\"}'); \
print(f'first_timestamp={docs[0].to_dict().get(\"timestamp\") if docs else \"<empty>\"}'); \
"

# Sanity-check the upstream Arboryx master log — duplicate IDs, out-of-order
# timestamps, malformed IDs, missing fields. Read-only; writes nothing back.
check-log:
	@docker compose exec robotics-ingest python /app/dev-utils/master_log_corrector.py --dry-run

# Re-extract one or many entries. Dry by default; WRITE=1 persists.
# Usage: make reextract ID=ROB-041726-001
#        make reextract ID=ROB-041726-001 WRITE=1 PV=v2
#        make reextract IDS=ROB-041726-001,ROB-041726-002 WRITE=1
reextract:
	@ids="$(if $(IDS),$(IDS),$(ID))"; \
	if [ -z "$$ids" ]; then echo "!! Set ID=ROB-... or IDS=a,b,c"; exit 1; fi; \
	for id in $$(echo "$$ids" | tr ',' ' '); do \
		docker compose exec robotics-ingest python /app/dev-utils/reextract.py "$$id" \
			$(if $(WRITE),--write) $(if $(PV),--prompt-version $(PV)); \
	done

# Run the whole (or a subset of the) extractor over Robotics entries and
# dump JSONL to /data/exports/backtests/ for eyeballing.
# Usage: make backtest LIMIT=10
#        make backtest IDS=ROB-041726-001,ROB-041726-002
# Re-check FROM/TO of stored directional relationships (src/direction.py).
# Works on the authoritative cloud DB; dry run unless APPLY=1. No "all":
#   make direction-audit ID=ROB-…            (or IDS=a,b,c)
#   make direction-audit FROM=2026-10-01 TO=2026-10-31
#   make direction-audit MISSING=1           (cards never checked)
#   make direction-audit RELS=@data/exports/direction_audit/unclear.txt ARTICLE=1
#                                            (re-check only listed edges, with the article)
#   … APPLY=1 → writes (generation-checked upload), then run make ingest-prod
direction-audit:
	@set -a; . ./.env.prod; set +a; \
	  docker compose run --rm --no-deps -v "$(CURDIR):/repo" -w /repo \
	    -v "$$FIREBASE_DEPLOY_KEY:/tmp/sa.json:ro" -e GOOGLE_APPLICATION_CREDENTIALS=/tmp/sa.json \
	    -e DUCKDB_GCS_BUCKET="$$DATA_BUCKET" -e DUCKDB_PATH=/tmp/robotics.duckdb -e GEMINI_API_KEY="$$GEMINI_API_KEY" \
	    --entrypoint python robotics-ingest dev-utils/direction_audit.py \
	    $(if $(ID),--id $(ID)) $(if $(IDS),--ids $(IDS)) $(if $(FROM),--from $(FROM)) $(if $(TO),--to $(TO)) \
	    $(if $(MISSING),--missing) $(if $(RELS),--rel-ids $(RELS)) $(if $(ARTICLE),--fetch-article) \
	    $(if $(DEDUPE_ALL),--dedupe-all) $(if $(REJECT_UNCLEAR),--reject-unclear) \
	    $(if $(APPLY),--apply)

# Entity cleanup (src/entities.py): LLM-judged merges + subsidiary/sister
# links on the authoritative cloud DB. entity-audit only writes a report;
# entity-apply replays a reviewed report (no LLM); unsure claims go to admin
# attention. Admin fixes always write.
#   make entity-audit        (or: make alias-audit — aliases unlike their entity's name; ALL=1 = every alias)
#   make entity-apply REPORT=data/exports/entity_audit/entity_audit_<ts>.jsonl
#   make entity-merge FROM="Hyundai Motors" INTO="Hyundai Motor Group"
#   make entity-link CHILD="Hyundai Rotem" PARENT="Hyundai Motor Group" [REL=sister_of]
ENTITY_AUDIT = set -a; . ./.env.prod; set +a; \
	  docker compose run --rm --no-deps -v "$(CURDIR):/repo" -w /repo \
	    -v "$$FIREBASE_DEPLOY_KEY:/tmp/sa.json:ro" -e GOOGLE_APPLICATION_CREDENTIALS=/tmp/sa.json \
	    -e DUCKDB_GCS_BUCKET="$$DATA_BUCKET" -e DUCKDB_PATH=/tmp/robotics.duckdb -e GEMINI_API_KEY="$$GEMINI_API_KEY" \
	    --entrypoint python robotics-ingest dev-utils/entity_audit.py
entity-audit:
	@$(ENTITY_AUDIT) --audit
alias-audit:
	@$(ENTITY_AUDIT) --alias-audit $(if $(ALL),--all-aliases)
entity-apply:
	@test -f "$(REPORT)" || { echo '!! usage: make entity-apply REPORT=<entity-audit report .jsonl>'; exit 1; }
	@$(ENTITY_AUDIT) --apply-report "$(REPORT)"
entity-merge:
	@test -n "$(FROM)" -a -n "$(INTO)" || { echo '!! usage: make entity-merge FROM="A" INTO="B"'; exit 1; }
	@$(ENTITY_AUDIT) --merge "$(FROM)=>$(INTO)"
entity-link:
	@test -n "$(CHILD)" -a -n "$(PARENT)" || { echo '!! usage: make entity-link CHILD="A" PARENT="B" [REL=sister_of]'; exit 1; }
	@case "$(REL)" in ""|subsidiary_of|sister_of) ;; *) echo '!! REL must be subsidiary_of or sister_of'; exit 1;; esac
	@$(ENTITY_AUDIT) $(if $(filter sister_of,$(REL)),--sister,--link) "$(CHILD)=>$(PARENT)"

# Browser tests (tests/ui/), two suites, both on a READ-ONLY prod snapshot; headless Chromium on the host (needs:
# pip install playwright && playwright install chromium). Nothing reaches prod.
#   1. Public site: a throwaway copy of frontend/ in .ui-test-site/ (gitignored) + a payload built from the snapshot.
#      Invariant checks: ego view, rel-type filter, layout, internal events, silent refresh (simulated Firestore).
#   2. Admin page: the REAL admin app in test mode (tests/ui/admin_server.py, container ckg-admin-uitest on
#      127.0.0.1:8791): fake signed-in admin, saves go to a local copy of the snapshot (the GCS bucket setting is
#      pointed at a non-existent bucket after the one read). Checks: reject → Rejected list restore, edit evidence/
#      subtype/mechanism + revert, add edge, typed-name delete guard, internal events.
UI_SITE := $(CURDIR)/.ui-test-site
ADMIN_UI_PORT := 8791
test-ui:
	@rm -rf "$(UI_SITE)" && mkdir -p "$(UI_SITE)" && cp -r frontend/. "$(UI_SITE)/" && rm -f "$(UI_SITE)/firebase-config.js"; \
	  set -a; . ./.env.prod; set +a; \
	  echo "── 1/2 public site ─────────────────────────────"; \
	  docker compose run --rm --no-deps -v "$(CURDIR):/repo:ro" -v "$(UI_SITE):/site" -w /repo \
	    -v "$$FIREBASE_DEPLOY_KEY:/tmp/sa.json:ro" -e GOOGLE_APPLICATION_CREDENTIALS=/tmp/sa.json \
	    -e GCP_PROJECT="$$GCP_PROJECT" -e DUCKDB_GCS_BUCKET="$$DATA_BUCKET" -e DUCKDB_PATH=/tmp/robotics.duckdb \
	    --entrypoint python robotics-ingest tests/ui/build_payload.py /site 2>&1 | grep -v "^INFO" | tail -1; \
	  python3 tests/ui/test_ui.py "$(UI_SITE)"; rc1=$$?; \
	  echo "── 2/2 admin page (test-mode server, local copy) ─"; \
	  docker rm -f ckg-admin-uitest >/dev/null 2>&1; \
	  docker compose run -d --rm --no-deps --name ckg-admin-uitest -p 127.0.0.1:$(ADMIN_UI_PORT):$(ADMIN_UI_PORT) \
	    -v "$(CURDIR):/repo:ro" -w /repo -v "$$FIREBASE_DEPLOY_KEY:/tmp/sa.json:ro" -e GOOGLE_APPLICATION_CREDENTIALS=/tmp/sa.json \
	    -e GCP_PROJECT="$$GCP_PROJECT" -e DUCKDB_GCS_BUCKET="$$DATA_BUCKET" -e DUCKDB_PATH=/tmp/robotics.duckdb \
	    -e PYTHONDONTWRITEBYTECODE=1 --entrypoint sh robotics-ingest \
	    -c 'pip -q install flask firebase-admin >/dev/null 2>&1; python tests/ui/admin_server.py $(ADMIN_UI_PORT)' >/dev/null 2>&1; \
	  for i in $$(seq 1 60); do curl -fsS http://127.0.0.1:$(ADMIN_UI_PORT)/__health >/dev/null 2>&1 && break; sleep 3; done; \
	  python3 tests/ui/test_admin_ui.py http://127.0.0.1:$(ADMIN_UI_PORT); rc2=$$?; \
	  docker rm -f ckg-admin-uitest >/dev/null 2>&1; \
	  if [ $$rc1 -ne 0 ] || [ $$rc2 -ne 0 ]; then echo "test-ui: FAILED (public=$$rc1 admin=$$rc2)"; exit 1; fi; \
	  echo "test-ui: all passed"

# One living data-cleanup checklist (concept entities, stray aliases, generic aliases), rebuilt in place from
# prod (read-only); your [x] ticks are kept. → data/open_items.md
open-items:
	@set -a; . ./.env.prod; set +a; \
	  docker compose run --rm --no-deps -v "$(CURDIR):/repo" -w /repo \
	    -v "$$FIREBASE_DEPLOY_KEY:/tmp/sa.json:ro" -e GOOGLE_APPLICATION_CREDENTIALS=/tmp/sa.json \
	    -e GCP_PROJECT="$$GCP_PROJECT" -e DUCKDB_GCS_BUCKET="$$DATA_BUCKET" -e DUCKDB_PATH=/tmp/robotics.duckdb \
	    --entrypoint python robotics-ingest dev-utils/cleanup_checklist.py

# rel 10072 class: partners_with edges whose mechanism is one-way → retype with the mechanism's direction.
# Plan (read-only + batched LLM, printed); APPLY=1 applies 5 per save via the admin write path
# (audited, revertible), stops on a failure, resumes on rerun. See dev-utils/fix_oneway_partners.py.
#   make fix-oneway-partners [APPLY=1]
fix-oneway-partners:
	@set -a; . ./.env.prod; set +a; \
	  docker compose run --rm --no-deps -v "$(CURDIR):/repo" -w /repo \
	    -v "$$FIREBASE_DEPLOY_KEY:/tmp/sa.json:ro" -e GOOGLE_APPLICATION_CREDENTIALS=/tmp/sa.json \
	    -e GCP_PROJECT="$$GCP_PROJECT" -e DUCKDB_GCS_BUCKET="$$DATA_BUCKET" -e DUCKDB_PATH=/tmp/robotics.duckdb -e GEMINI_API_KEY="$$GEMINI_API_KEY" \
	    --entrypoint python robotics-ingest dev-utils/fix_oneway_partners.py $(if $(APPLY),--apply,) $(if $(LIMIT),--limit $(LIMIT),)

# Stale card images: card data changed after its card PNG / graph poster was
# rendered (live Firestore doc update_time vs bucket image time). Covers every
# kind of fix (admin edits, direction fixes, merges, re-extraction). Also finds
# ORPHANED images (card deleted / merged away; ids still in a live card's
# merged_from are kept). Writes fixed files data/render_stale.txt, .ids and
# data/render_orphans.ids. APPLY=1 then force-re-renders exactly the stale cards
# on the prod render service, 3 per call (service timeout 120s; needs gcloud
# login) and, only if every chunk succeeded, deletes the orphan images at the end
# (each id re-checked first; blocked on a suspicious read). Exit 1 on any failure.
#   make render-stale [APPLY=1]
render-stale:
	@set -a; . ./.env.prod; set +a; \
	  ids_file=$$(docker compose run --rm --no-deps -v "$(CURDIR):/repo" -w /repo \
	    -v "$$FIREBASE_DEPLOY_KEY:/tmp/sa.json:ro" -e GOOGLE_APPLICATION_CREDENTIALS=/tmp/sa.json \
	    -e GCP_PROJECT="$$GCP_PROJECT" -e CARDS_BUCKET="$$CARDS_BUCKET" \
	    --entrypoint python robotics-ingest dev-utils/render_stale.py | tail -1) && test -f "$$ids_file" || exit 1; \
	  ids=$$(tr -d '[:space:]' < "$$ids_file"); \
	  if [ -z "$(APPLY)" ]; then echo "report: $${ids_file%.ids}.txt  (APPLY=1 to re-render)"; exit 0; fi; \
	  if [ -z "$$ids" ]; then echo "nothing to re-render"; fi; \
	  URL=$$(gcloud run services describe robotics-render --region us-central1 --project "$$GCP_PROJECT" \
	    --format='value(status.url)') || { echo "!! gcloud login needed: gcloud auth login"; exit 1; }; \
	  failed=""; \
	  for chunk in $$(echo "$$ids" | tr ',' '\n' | xargs -n 3 | tr ' ' ','); do \
	    TOKEN=$$(gcloud auth print-identity-token) || { echo "!! gcloud token failed; not run: $$chunk$$failed"; exit 1; }; \
	    list=$$(echo "$$chunk" | sed 's/,/","/g'); \
	    printf '%s → ' "$$chunk"; \
	    resp=$$(curl -sS --max-time 320 -w '\n%{http_code}' -X POST "$$URL/render-batch" \
	      -H "Authorization: Bearer $$TOKEN" -H "Content-Type: application/json" \
	      -d "{\"card_ids\":[\"$$list\"],\"force\":true,\"recaps\":false}"); \
	    code=$$(echo "$$resp" | tail -1); \
	    if [ "$$code" = "200" ] && echo "$$resp" | sed '$$d' | python3 dev-utils/render_stale.py --summarize; \
	    then :; else echo "  !! HTTP $$code — will stay stale"; failed="$$failed,$$chunk"; fi; \
	  done; \
	  if [ -n "$$failed" ]; then echo "FAILED (rerun make render-stale APPLY=1): $${failed#,} — orphans NOT deleted"; exit 1; fi; \
	  echo "all chunks OK"; \
	  docker compose run --rm --no-deps -v "$(CURDIR):/repo" -w /repo \
	    -v "$$FIREBASE_DEPLOY_KEY:/tmp/sa.json:ro" -e GOOGLE_APPLICATION_CREDENTIALS=/tmp/sa.json \
	    -e GCP_PROJECT="$$GCP_PROJECT" -e CARDS_BUCKET="$$CARDS_BUCKET" \
	    --entrypoint python robotics-ingest dev-utils/render_stale.py --delete-orphans data/render_orphans.ids

# Re-extract specific cards on the authoritative cloud DB (same path as a
# cloud ingest: direction check + LLM entity resolution). Dry run unless APPLY=1.
#   make reextract-prod IDS=ROB-…,ROB-… [APPLY=1]   (IDS=@file also works)
reextract-prod:
	@test -n "$(IDS)" || { echo '!! usage: make reextract-prod IDS=ROB-…,ROB-… [APPLY=1]'; exit 1; }
	@set -a; . ./.env.prod; set +a; \
	  docker compose run --rm --no-deps -v "$(CURDIR):/repo" -w /repo \
	    -v "$$FIREBASE_DEPLOY_KEY:/tmp/sa.json:ro" -e GOOGLE_APPLICATION_CREDENTIALS=/tmp/sa.json \
	    -e DUCKDB_GCS_BUCKET="$$DATA_BUCKET" -e DUCKDB_PATH=/tmp/robotics.duckdb -e GEMINI_API_KEY="$$GEMINI_API_KEY" \
	    --entrypoint python robotics-ingest dev-utils/reextract_prod.py --ids "$(IDS)" $(if $(APPLY),--apply)

# Card embeddings for semantic/hybrid search (src/embed.py). Reads the cloud
# DuckDB (no push), writes vectors onto existing CKG card docs. No "all".
#   make embed CARD=ROB-… | FROM=2026-08-01 TO=2026-10-31 | MISSING=1 [DRY=1]
embed:
	@set -a; . ./.env.prod; set +a; \
	  docker compose run --rm --no-deps -v "$(CURDIR):/repo" -w /repo \
	    -v "$$FIREBASE_DEPLOY_KEY:/tmp/sa.json:ro" -e GOOGLE_APPLICATION_CREDENTIALS=/tmp/sa.json \
	    -e DUCKDB_GCS_BUCKET="$$DATA_BUCKET" -e DUCKDB_PATH=/tmp/robotics.duckdb -e GEMINI_API_KEY="$$GEMINI_API_KEY" \
	    --entrypoint python robotics-ingest dev-utils/embed_cards.py \
	    $(if $(CARD),--card $(CARD)) $(if $(IDS),--ids $(IDS)) $(if $(FROM),--from $(FROM)) $(if $(TO),--to $(TO)) \
	    $(if $(MISSING),--missing) $(if $(DRY),--dry-run)

# One-time (2026-11-04): move card vectors off the card docs the web app loads.
vectors-move:
	@set -a; . ./.env.prod; set +a; \
	  docker compose run --rm --no-deps -v "$(CURDIR):/repo" -w /repo \
	    -v "$$FIREBASE_DEPLOY_KEY:/tmp/sa.json:ro" -e GOOGLE_APPLICATION_CREDENTIALS=/tmp/sa.json \
	    --entrypoint python robotics-ingest dev-utils/move_vectors.py

backtest:
	@docker compose exec robotics-ingest python /app/dev-utils/backtest.py \
		$(if $(LIMIT),--limit $(LIMIT)) $(if $(IDS),--ids $(IDS))

render:
	@test -n "$(CARD_ID)" || (echo "!! Set CARD_ID=ROB-MMDDYY-NNN" && exit 1)
	@curl -fsS -X POST http://localhost:$(RENDER_PORT)/render \
		-H "Content-Type: application/json" \
		-d '{"card_id":"$(CARD_ID)"}' | jq .

# Render PNGs. Three modes — all idempotent (skip if PNG exists, FORCE=1 to override):
#   make render-batch                           # all unrendered
#   make render-batch LIMIT=N                   # N latest catalysts
#   make render-batch FROM=ROB-... LIMIT=N      # N starting at this entry_id (oldest-forward)
render-batch:
	@force="$(if $(FORCE),true,false)"; \
	body='{"force":'"$$force"; \
	[ -n "$(FROM)" ] && body=$$body',"from_id":"$(FROM)"'; \
	[ -n "$(LIMIT)" ] && body=$$body',"limit":$(LIMIT)'; \
	body=$$body'}'; \
	curl -fsS -X POST http://localhost:$(RENDER_PORT)/render-batch \
		-H "Content-Type: application/json" \
		-d "$$body" | jq .

# Render progress: how many catalysts in DuckDB vs how many PNGs on disk.
# No persistent cursor exists — the gap between these counts IS the backlog.
render-status:
	@total=$$(docker compose exec -T duckdb duckdb /data/robotics.duckdb -readonly -noheader -list \
		"SELECT COUNT(*) FROM catalysts;" 2>/dev/null | tr -d '[:space:]'); \
	if [ -z "$$total" ]; then \
		echo "  DuckDB is locked (ingest/sweep running) — try again in a minute."; exit 0; \
	fi; \
	rendered=$$(ls data/exports/card_images/*.png 2>/dev/null | wc -l); \
	missing=$$(( total - rendered )); \
	printf "  %-24s %s\n" "catalysts in DuckDB" "$$total"; \
	printf "  %-24s %s\n" "PNGs rendered locally" "$$rendered"; \
	printf "  %-24s %s\n" "missing PNGs" "$$missing"; \
	if [ "$$missing" -gt 0 ]; then \
		echo ""; echo "Catch up:  make render-batch  (or LIMIT=N for a bounded run)"; \
	fi

# Resolve social handles (verify-or-abstain, no LLM) for company entities
# that don't have a cached decision yet. Idempotent — abstains are cached,
# only 'blocked' (authwalled) entities are retried. After a sweep, re-run
# `make export` so cards.json / Firestore pick up the new handles.
handles:
	@body='{"sweep":true'; \
	[ -n "$(LIMIT)" ] && body=$$body',"limit":$(LIMIT)'; \
	body=$$body'}'; \
	curl -fsS -X POST http://localhost:$(HANDLE_PORT)/ \
		-H "Content-Type: application/json" \
		-d "$$body" | jq .

# Report every entity/channel without a usable handle: attempted-but-
# unresolved rows (with the why in `comment`) + never-attempted entities.
handles-unresolved:
	@curl -fsS -X POST http://localhost:$(HANDLE_PORT)/ \
		-H "Content-Type: application/json" \
		-d '{"report":"unresolved"}' | jq .

# Manually set handles for one entity (source=human, wins over auto):
#   make handles-set ENTITY='Figure AI' SET='x:@Figure_robot,linkedin:@figure-ai,reddit:@robotics'
# Empty value = forced abstain ("never tag this entity on that channel").
handles-set:
	@test -n "$(ENTITY)" -a -n "$(SET)" || (echo "!! Set ENTITY='Figure AI' SET='x:@abc,linkedin:@xyz'" && exit 1)
	@hmap=$$(echo "$(SET)" | python3 -c 'import json,sys; print(json.dumps(dict((p.split(":",1)+[""])[:2] for p in sys.stdin.read().strip().split(",") if p.strip())))'); \
	curl -fsS -X POST http://localhost:$(HANDLE_PORT)/ \
		-H "Content-Type: application/json" \
		-d "{\"set\":{\"entity\":\"$(ENTITY)\",\"handles\":$$hmap}}" | jq .

# Re-verify cached handles under the current resolution logic (fresh SERP
# + context + ambiguity guard). Resumable: audited rows are stamped and
# skipped on the next run; blocked (quota/network) rows keep their old
# value and retry. 'human' rows are never touched.
#   make reaudit                          # all rows with confidence < 0.9
#   make reaudit MAXCONF=0.8 LIMIT=100    # tune filter / batch size
#   make reaudit CHANNELS=linkedin        # one channel (default: both)
#   make reaudit ENTITIES='Foxconn; LG Electronics'   # specific names
#   make reaudit FORCE=1                  # re-audit already-audited rows too
reaudit:
	@body='{"reaudit":{'; \
	chans="$(if $(CHANNELS),$(CHANNELS),linkedin,x)"; \
	chjson=$$(echo "$$chans" | python3 -c 'import json,sys; print(json.dumps([c.strip() for c in sys.stdin.read().split(",") if c.strip()]))'); \
	body=$$body'"channels":'$$chjson; \
	[ -n "$(MAXCONF)" ] && body=$$body',"max_confidence":$(MAXCONF)'; \
	[ -n "$(LIMIT)" ] && body=$$body',"limit":$(LIMIT)'; \
	[ -n "$(FORCE)" ] && body=$$body',"force":true'; \
	[ -n "$(ENTITIES)" ] && body=$$body',"entities":"$(ENTITIES)"'; \
	body=$$body'}}'; \
	curl -fsS --max-time 590 -X POST http://localhost:$(HANDLE_PORT)/ \
		-H "Content-Type: application/json" \
		-d "$$body" | jq .

# Searches remaining per provider until the next credit refill.
search-budget:
	@curl -fsS -X POST http://localhost:$(HANDLE_PORT)/ \
		-H "Content-Type: application/json" \
		-d '{"budget":true}' | jq .

# Look up handles for specific entity names (resolves + caches on miss).
handles-lookup:
	@test -n "$(ENTITIES)" || (echo "!! Set ENTITIES='Figure AI,Humanoid'" && exit 1)
	@names=$$(echo "$(ENTITIES)" | python3 -c 'import json,sys; print(json.dumps([s.strip() for s in sys.stdin.read().split(",") if s.strip()]))'); \
	curl -fsS -X POST http://localhost:$(HANDLE_PORT)/ \
		-H "Content-Type: application/json" \
		-d "{\"entities\":$$names,\"channels\":[\"linkedin\",\"x\"]}" | jq .

# ── DB + frontend ──────────────────────────────────────────────────

db:
	docker compose exec duckdb duckdb /data/robotics.duckdb

db-query:
	@test -n "$(Q)" || (echo "!! Set Q='SELECT ...'" && exit 1)
	@docker compose exec duckdb duckdb /data/robotics.duckdb -c "$(Q)"

frontend:
	@echo "Opening http://localhost:$(FRONTEND_PORT) ..."
	@(command -v xdg-open && xdg-open http://localhost:$(FRONTEND_PORT)) || \
	 (command -v open && open http://localhost:$(FRONTEND_PORT)) || \
	 echo "Open http://localhost:$(FRONTEND_PORT) manually."

open: frontend

# ── GCP deploy ─────────────────────────────────────────────────────
# Prod backend = one command: `make deploy`. It reads .env.prod, generates
# Terraform vars, pushes secrets, builds/pushes artifacts, and applies.
# See DEPLOYMENT.md for the full local + prod runbook.

# Single-project deployment: GCP_PROJECT is the only project that matters.
# Verifies tooling + active gcloud account + project-level IAM admin
# before `terraform apply` tries to write IAM bindings.
# Remove a MERGED worktree or ship/* branch everywhere — worktree dir,
# local branch, remote branch. Same tool as soljet-postiz's worktree-clean.
# Usage: make worktree-clean <name|ship/branch> [FORCE=1]
worktree-clean:
	@./dev-utils/worktree-clean.sh "$(filter-out $@,$(MAKECMDGOALS))" "FORCE=$(FORCE)"

# Positional name support (`make worktree-clean <name>`): turn the trailing
# goal into a no-op so make doesn't error. Scoped to worktree-clean runs.
ifeq (worktree-clean,$(firstword $(MAKECMDGOALS)))
$(if $(filter-out worktree-clean,$(MAKECMDGOALS)),\
     $(eval $(filter-out worktree-clean,$(MAKECMDGOALS)):;@:))
endif

# Push the current work as a PR branch. Adapted from soljet-postiz's ship
# target. If the tree is dirty, m="message" is required and everything is
# committed first. If on main, a ship/<UTC-stamp> branch is cut from HEAD
# (never pushes main directly). Then: push -u + gh pr create --fill.
# Emulator tests for tools/frontend-deploy/firestore.rules (whole-DB ruleset
# shared with arboryx-admin). Runs in Docker, touches nothing live.
# Product catalog item for this sector (config/products/items/<sector>).
# deploy-frontend runs this automatically; standalone for one-off/dry runs.
seed-product:
	@set -a; . ./.env.prod; set +a; \
	  [ -n "$$FIREBASE_DEPLOY_KEY" ] && export GOOGLE_APPLICATION_CREDENTIALS="$$FIREBASE_DEPLOY_KEY"; \
	  python3 tools/frontend-deploy/seed_product.py "$$GCP_PROJECT" "$$SECTOR" $(if $(DRY),--dry-run)

rules-test:
	@docker run --rm -v "$(CURDIR)/tools/frontend-deploy/rules-test:/t:ro" \
	  -v "$(CURDIR)/tools/frontend-deploy:/rules:ro" node:22-bookworm bash /t/run.sh

ship:
	@command -v gh >/dev/null || { echo "!! gh CLI not installed"; exit 2; }
	@git remote get-url origin >/dev/null 2>&1 || { echo "!! no origin remote — git remote add origin <url>"; exit 2; }
	@if ! git diff --quiet || ! git diff --cached --quiet || [ -n "$$(git ls-files --others --exclude-standard)" ]; then \
	  test -n "$(m)" || { echo 'uncommitted changes — usage: make ship m="your message"'; exit 2; }; \
	  git add -A && git commit -m "$(m)"; \
	fi
	@branch=$$(git rev-parse --abbrev-ref HEAD); \
	if [ "$$branch" = "main" ]; then \
	  branch="ship/$$(date -u +%Y%m%d-%H%M)"; \
	  git switch -c "$$branch"; \
	fi; \
	git push -u origin "$$branch" && \
	gh pr create --fill --base main --head "$$branch"

deploy-preflight:
	@bash -euo pipefail -c '\
	fail=0; \
	row() { printf "  %-40s %s\n" "$$1" "$$2"; }; \
	echo "Deploy preflight"; echo ""; \
	echo "── Tooling ───────────────────────────────────────────────"; \
	if command -v gcloud >/dev/null 2>&1; then row "gcloud installed" "OK"; else row "gcloud installed" "FAIL"; fail=1; fi; \
	if command -v terraform >/dev/null 2>&1; then row "terraform installed" "OK"; else row "terraform installed" "FAIL"; fail=1; fi; \
	active=$$(gcloud auth list --filter=status:ACTIVE --format="value(account)" 2>/dev/null || true); \
	if [ -n "$$active" ]; then row "gcloud active account" "$$active"; else row "gcloud active account" "FAIL — gcloud auth login"; fail=1; fi; \
	echo ""; echo "── .env.prod ─────────────────────────────────────────────"; \
	if [ -f .env.prod ]; then row ".env.prod present" "OK"; else row ".env.prod present" "FAIL — cp .env.prod.example .env.prod"; fail=1; exit $$fail; fi; \
	proj=$$(grep -E "^GCP_PROJECT=" .env.prod | head -1 | cut -d= -f2- | tr -d "[:space:]" || true); \
	if [ -n "$$proj" ]; then row "GCP_PROJECT set" "$$proj"; else row "GCP_PROJECT set" "FAIL — set GCP_PROJECT in .env.prod"; fail=1; fi; \
	echo ""; echo "── IAM admin on $$proj ───────────────────────────────────"; \
	if [ -n "$$proj" ] && [ -n "$$active" ]; then \
	  roles=$$(gcloud projects get-iam-policy "$$proj" --flatten="bindings[].members" --filter="bindings.members:$$active" --format="value(bindings.role)" 2>/dev/null || true); \
	  if echo "$$roles" | grep -qE "roles/(owner|resourcemanager.projectIamAdmin)"; then \
	    row "$$active can set IAM on $$proj" "OK"; \
	  else \
	    row "$$active can set IAM on $$proj" "WARN — not Owner/projectIamAdmin (non-blocking)"; \
	    echo "      Terraform creates service-account role bindings, which need"; \
	    echo "      roles/owner or roles/resourcemanager.projectIamAdmin on the project."; \
	  fi; \
	else \
	  row "IAM admin" "SKIP (project_id or gcloud login missing)"; \
	fi; \
	echo ""; \
	if [ "$$fail" -eq 0 ]; then echo "Preflight passed. Safe to run: make deploy"; else echo "$$fail check(s) failed."; exit 1; fi'

# One command, prod backend. Reads .env.prod → generates Terraform vars,
# pushes secrets, zips/builds artifacts, terraform apply. See dev-utils/deploy.sh.
deploy: deploy-preflight
	@bash dev-utils/deploy.sh

# One-time prod bootstrap: push the current LOCAL DuckDB's catalysts +
# graph to Firestore CKG-<sector>, and local PNGs to Firebase Storage —
# without an ingest run. After this, prod ingest keeps Firestore current.
# Needs `make up` running and credentials with Firestore + Storage write.
#
# RETIRED (2026-10-27): the cloud owns the pipeline since the 2026-07-28
# handover — gs://robotics-data/robotics.duckdb is authoritative and the
# local DB is stale. This target would overwrite prod Firestore with stale
# cards, and since exports became delta-only (export_state hashes live in the
# GCS DB, not the local one) prod would never self-heal it. Blocked unless
# ALLOW_LOCAL_FIRESTORE_SYNC=1 for a deliberate new-environment bootstrap;
# afterwards run the next prod export with FIRESTORE_EXPORT_FULL_SYNC=true.
firestore-sync:
	@[ "$(ALLOW_LOCAL_FIRESTORE_SYNC)" = "1" ] || { \
	  echo "!! firestore-sync is retired: prod Firestore is written by the cloud ingest from"; \
	  echo "   gs://robotics-data/robotics.duckdb. Syncing the stale LOCAL DB would overwrite"; \
	  echo "   prod cards, and delta export would not repair them. Use: make ingest-prod"; \
	  echo "   (Fresh-environment bootstrap only: ALLOW_LOCAL_FIRESTORE_SYNC=1, then run the next"; \
	  echo "   prod export with FIRESTORE_EXPORT_FULL_SYNC=true.)"; exit 1; }
	@test -f .env.prod || (echo "!! .env.prod missing — cp .env.prod.example .env.prod" && exit 1)
	@echo "One-time backfill: local DuckDB → Firestore CKG-<sector> + PNGs → Firebase Storage"
	@set -a; . ./.env.prod; set +a; \
	docker compose exec -T \
		-e FIRESTORE_EXPORT_ENABLED=true \
		-e STORAGE_UPLOAD_ENABLED=true \
		-e FIRESTORE_EXPORT_COLLECTION="CKG-$$SECTOR" \
		-e STORAGE_BUCKET="$$CARDS_BUCKET" \
		robotics-ingest python -c "import json; from src.config import load_config; from src.firestore_export import export_to_firestore; print(json.dumps(export_to_firestore(load_config()), indent=2, default=str))"

# Frontend → Firebase Hosting. Separate from `make deploy` (which does the
# backend pipeline) because Hosting needs firebase-tools + a .firebaserc.
deploy-frontend:
	./tools/frontend-deploy/deploy.sh

# One-time: create a Firebase deploy service account + key for headless
# `make deploy-frontend`. Replaces the deprecated `firebase login:ci` token —
# a SA key never expires and needs no browser re-auth. Writes
# FIREBASE_DEPLOY_KEY into .env.prod. Run once, as a project Owner.
firebase-sa:
	./dev-utils/firebase-sa.sh

# One-time: link the Firebase Hosting site to CUSTOM_DOMAIN (e.g.
# robotics.arboryx.ai) — registers the custom domain with Firebase and
# creates the required DNS records in Cloudflare. Needs CF_API_TOKEN in
# .env.prod. Idempotent — re-run to re-check provisioning status.
link-domain:
	python3 dev-utils/link_domain.py

# ── Dev ────────────────────────────────────────────────────────────

test:
	@echo "Phase 1 ticket 1.9 — wire pytest across tools/."
	@false

fmt:
	@command -v ruff >/dev/null && ruff format tools/ || echo "(ruff not installed)"
	@command -v terraform >/dev/null && (cd tools/infra && terraform fmt) || true
