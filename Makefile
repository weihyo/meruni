.DEFAULT_GOAL := help
SHELL := /usr/bin/env bash
.SHELLFLAGS := -euo pipefail -c

OPTIMIZE ?= safe
REF_VERSION ?= 0.3.3
REF_PKG ?=

ifeq ($(OPTIMIZE),debug)
RELEASE_FLAG :=
else
RELEASE_FLAG := --release=$(OPTIMIZE)
endif

.PHONY: help build node fmt fmt-check test verify check typecheck bench bench-node \
	eval eval-check eval-docs eval-ref compare-ref gallery measure clean

help: ## Show available targets
	@awk 'BEGIN {FS = ":.*## "} /^[a-zA-Z0-9_-]+:.*## / {printf "  \033[36m%-14s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)

build: ## Build CLI and all native bindings (OPTIMIZE=safe|fast|small|debug)
	zig build install $(RELEASE_FLAG)

node: ## Build only the Node-API native module
	zig build node $(RELEASE_FLAG)

fmt: ## Format Zig sources in place
	zig build fmt

fmt-check: ## Check Zig source formatting without modifying files
	zig build fmt-check

test: ## Run formatting check and Zig unit tests (core + bridge)
	zig build fmt-check test $(RELEASE_FLAG)

verify: ## Run full cross-entry verification suite
	./verify.sh $(RELEASE_FLAG)

check: ## Run repository file and format hooks via hk
	hk check --all

typecheck: ## Run TypeScript strict type-check on examples/ via temporary tsc install
	@set -euo pipefail; \
	tmp=$$(mktemp -d); \
	trap 'rm -rf "$$tmp"' EXIT; \
	npm install --prefix "$$tmp" --ignore-scripts --no-audit typescript @types/node >/dev/null; \
	"$$tmp/node_modules/.bin/tsc" --noEmit --strict --target ES2023 --module NodeNext --moduleResolution NodeNext --skipLibCheck --types node --typeRoots "$$tmp/node_modules/@types" examples/meruni-native.d.cts examples/demo.cts

bench: ## Run Zig in-memory render benchmark (ReleaseSafe)
	zig build bench

bench-node: node ## Run Node-API render benchmark
	node scripts/bench-node.mjs

eval: node ## Print offline complex-diagram comparison table against persisted lovely-mermaid baseline
	node scripts/eval-complex.mjs

eval-check: node ## Verify all complex-diagram invariants offline (zero network)
	node scripts/eval-complex.mjs --check

eval-docs: node ## Regenerate docs/eval-complex.md and docs/eval-complex.html offline
	node scripts/eval-complex.mjs --write-docs

eval-ref: node ## Refresh fixtures/eval/lovely-0.3.3.json from lovely-mermaid and regenerate eval docs (optional REF_PKG=path)
	@set -euo pipefail; \
	pkg="$(REF_PKG)"; \
	tmp=""; \
	trap '[ -n "$$tmp" ] && rm -rf "$$tmp"' EXIT; \
	if [ -z "$$pkg" ]; then \
		tmp=$$(mktemp -d); \
		npm install --prefix "$$tmp" --ignore-scripts --no-audit "lovely-mermaid@$(REF_VERSION)"; \
		pkg="$$tmp/node_modules/lovely-mermaid"; \
	fi; \
	node scripts/eval-complex.mjs --refresh-ref "$$pkg" --write-docs

compare-ref: build ## Run full reference parity suite against lovely-mermaid (optional REF_PKG=path)
	@set -euo pipefail; \
	pkg="$(REF_PKG)"; \
	tmp=$$(mktemp -d); \
	trap 'rm -rf "$$tmp"' EXIT; \
	if [ -z "$$pkg" ]; then \
		npm install --prefix "$$tmp/ref" --ignore-scripts --no-audit "lovely-mermaid@$(REF_VERSION)"; \
		pkg="$$tmp/ref/node_modules/lovely-mermaid"; \
	fi; \
	node scripts/compare-reference.mjs "$$pkg"; \
	node scripts/audit-syntax.mjs "$$pkg/dist/index.js" zig-out/bin/meruni "$$tmp/audit"; \
	diff -u fixtures/parity/syntax-audit.tsv "$$tmp/audit/syntax-audit.tsv"; \
	node scripts/probe-combinations.mjs "$$pkg/dist/index.js" zig-out/bin/meruni; \
	node scripts/eval-complex.mjs --check

gallery: ## Regenerate docs/gallery.md and preview.html from checked-in CLI snapshots
	python3 scripts/build-gallery.py

measure: node ## Run layout metrics and stability checks on repository fixtures
	node scripts/measure-layout.mjs
	node scripts/measure-layout.mjs --stability

clean: ## Remove zig-out and .zig-cache build artifacts
	rm -rf zig-out .zig-cache
