# SPDX-License-Identifier: MPL-2.0
# Makefile - build, test and package Irundykue-syry.
#
# Requires GNU make and bash. Run "make help" for the list of targets.
#
# The Makefile is the only build-time driver besides build.zig. It generates
# project.syryaml with the Idris 2 generator, builds the kernel, inserts Forth
# source files into the kernel under QEMU, runs the golden-output tests and
# assembles the release bundle. The same Makefile is shipped inside the bundle,
# where "run", "test" and "check-insertion" work without any sources.

SHELL := /bin/bash

# ---------------------------------------------------------------------------
# Configuration (override on the command line, for example: make run FILES=a.4th)
# ---------------------------------------------------------------------------

IDRIS2   ?= idris2
ZIG      ?= zig
QEMU     ?= qemu-system-aarch64
MEMORY   ?= 512M
TIMEOUT  ?= 30
FILES    ?=
ANY_EXT  ?=
VERBOSE  ?=
VERSION  ?=
GEN_SRC  ?= configuration_file_Generate.idr
GEN_ARGS ?=
TEST_DIR ?= test
CACHE    ?= .cache

KERNEL_NAME  := irundykue-syry.elf
KERNEL_BUILT := zig-out/bin/$(KERNEL_NAME)
KERNEL_BIN   := zig-out/bin/irundykue-syry.bin
KERNEL       ?= $(if $(wildcard $(KERNEL_NAME)),$(KERNEL_NAME),$(KERNEL_BUILT))

# The insertion image format. These constants must match the kernel
# (src/Irundykue/Codegen/AArch64.idr).
IMAGE_MAGIC := SYRYIN01
INPUT_ADDR  := 0x41000000
INPUT_MAX   := 1048576
BANNER      := ^irundykue-syry: cold boot at EL

TIMEOUT_CMD    := $(shell command -v timeout 2>/dev/null || command -v gtimeout 2>/dev/null)
TIMEOUT_PREFIX := $(if $(and $(TIMEOUT_CMD),$(filter-out 0,$(TIMEOUT))),$(TIMEOUT_CMD) $(TIMEOUT)s)
SHA256         := $(shell command -v sha256sum >/dev/null 2>&1 && echo sha256sum || echo shasum -a 256)
QEMU_FLAGS     := -M virt -cpu max -m $(MEMORY) -nographic -nic none

GEN_DIR := $(CACHE)/configuration_file_Generate
GEN_EXE := $(GEN_DIR)/exec/configuration_file_Generate
WORK    := $(CACHE)/make

MANIFEST_ARGS := $(GEN_ARGS)$(if $(VERSION), --version $(VERSION))

KERNEL_SOURCES := $(shell find src -type f \( -name '*.idr' -o -name '*.S' -o -name '*.ld' \) 2>/dev/null) \
                  $(wildcard build.zig irundykue.ipkg)

TESTS        := $(sort $(patsubst $(TEST_DIR)/%.tatatina,%,$(wildcard $(TEST_DIR)/*.tatatina)))
STATUS_FILES := $(addprefix $(WORK)/test/,$(addsuffix .status,$(TESTS)))

.DEFAULT_GOAL := all

# ---------------------------------------------------------------------------
# Shell helpers shared by the recipes
# ---------------------------------------------------------------------------

# make_image OUT FILE...: concatenate the files (carriage returns removed, so
# that CRLF sources behave like LF ones) and prefix the 16-byte header (magic,
# little-endian length). qemu_run [IMAGE]: run the kernel.
# run_test NAME: run one golden test and write its status file.
define SH_LIB
make_image() { \
  out=$$1; shift; payload=$$(mktemp); \
  for f in "$$@"; do \
    [ -f "$$f" ] || { echo "error: file not found: $$f" >&2; rm -f "$$payload"; return 1; }; \
    case "$$f" in \
      *.4th|*.tatatina|*.irundykue) ;; \
      *) if [ -z "$(ANY_EXT)" ]; then echo "error: $$f: expected .4th, .tatatina or .irundykue (set ANY_EXT=1 to allow other files)" >&2; rm -f "$$payload"; return 1; fi ;; \
    esac; \
    tr -d '\r' < "$$f" >> "$$payload"; printf '\n' >> "$$payload"; \
  done; \
  len=$$(wc -c < "$$payload" | tr -d '[:space:]'); \
  if [ "$$len" -gt $(INPUT_MAX) ]; then echo "error: the payload is $$len bytes; the limit is $(INPUT_MAX)" >&2; rm -f "$$payload"; return 1; fi; \
  mkdir -p "$$(dirname "$$out")"; \
  { printf '%s' '$(IMAGE_MAGIC)'; i=0; while [ $$i -lt 8 ]; do printf '%b' "\\x$$(printf '%02x' $$(( (len >> (8 * i)) & 255 )))"; i=$$((i + 1)); done; cat "$$payload"; } > "$$out"; \
  rm -f "$$payload"; \
}; \
qemu_run() { \
  if [ -n "$$1" ]; then \
    $(TIMEOUT_PREFIX) $(QEMU) $(QEMU_FLAGS) -kernel '$(KERNEL)' -device "loader,file=$$1,addr=$(INPUT_ADDR),force-raw=on"; \
  else \
    $(QEMU) $(QEMU_FLAGS) -kernel '$(KERNEL)'; \
  fi; \
}; \
run_test() { \
  name=$$1; src='$(TEST_DIR)'/$$name.tatatina; golden='$(TEST_DIR)'/$$name.expected; \
  dir='$(WORK)/test'; sf=$$dir/$$name.status; mkdir -p "$$dir"; \
  xfail=0; \
  if [ -f '$(TEST_DIR)/XFAIL' ] && sed 's/[#].*//; s/^[[:space:]]*//; s/[[:space:]]*$$//' '$(TEST_DIR)/XFAIL' | grep -qx -- "$$name"; then xfail=1; fi; \
  if [ ! -f "$$golden" ]; then printf 'FAIL\t%s\tno %s.expected\n' "$$name" "$$name" > "$$sf"; return 0; fi; \
  needs=''; nf='$(TEST_DIR)'/$$name.needs; \
  if [ -f "$$nf" ]; then needs=$$(sed 's/[#].*//; s/^[[:space:]]*//; s/[[:space:]]*$$//' "$$nf" | awk 'NF'); fi; \
  if ! make_image "$$dir/$$name.img" $$needs "$$src" 2> "$$dir/$$name.err"; then printf 'FAIL\t%s\tcould not build the insertion image\n' "$$name" > "$$sf"; cat "$$dir/$$name.err" >> "$$sf"; return 0; fi; \
  rc=0; qemu_run "$$dir/$$name.img" > "$$dir/$$name.raw" 2> "$$dir/$$name.err" || rc=$$?; \
  if [ $$rc -ne 0 ]; then printf 'FAIL\t%s\tthe run ended with status %s\n' "$$name" "$$rc" > "$$sf"; tail -n 5 "$$dir/$$name.err" >> "$$sf"; return 0; fi; \
  if ! tr -d '\r' < "$$dir/$$name.raw" | grep -q '$(BANNER)'; then printf 'FAIL\t%s\tno boot banner in the output\n' "$$name" > "$$sf"; return 0; fi; \
  tr -d '\r' < "$$dir/$$name.raw" | sed -n '/$(BANNER)/,$$p' | sed '1d' | sed 's/[[:space:]]*$$//' > "$$dir/$$name.actual"; \
  sed 's/[[:space:]]*$$//' "$$golden" > "$$dir/$$name.golden"; \
  if diff -u --label "$$name.expected" --label "$$name (actual)" "$$dir/$$name.golden" "$$dir/$$name.actual" > "$$dir/$$name.diff"; then \
    if [ $$xfail -eq 1 ]; then printf 'XPASS\t%s\tunexpected pass: remove it from XFAIL\n' "$$name" > "$$sf"; else printf 'PASS\t%s\t\n' "$$name" > "$$sf"; fi; \
  else \
    if [ $$xfail -eq 1 ]; then printf 'XFAIL\t%s\tknown to fail\n' "$$name" > "$$sf"; else printf 'FAIL\t%s\toutput differs\n' "$$name" > "$$sf"; fi; \
    cat "$$dir/$$name.diff" >> "$$sf"; \
  fi; \
}
endef

# ---------------------------------------------------------------------------
# Kernel
# ---------------------------------------------------------------------------

.PHONY: all kernel typecheck
all: kernel ## Build the kernel (default)

kernel: $(KERNEL) ## Build zig-out/bin/irundykue-syry.elf and .bin

$(KERNEL_BUILT): $(KERNEL_SOURCES)
	$(ZIG) build
	@touch $(KERNEL_BUILT) $(KERNEL_BIN)

typecheck: ## Type-check and build the Idris 2 package
	$(IDRIS2) --build irundykue.ipkg

# ---------------------------------------------------------------------------
# Manifest: project.syryaml is generated, never edited by hand
# ---------------------------------------------------------------------------

.PHONY: manifest manifest-check scaffold FORCE
FORCE:

$(GEN_SRC):
	@echo "error: the generator source $@ was not found (set GEN_SRC=...)" >&2; false

$(GEN_EXE): $(GEN_SRC)
	@command -v $(IDRIS2) >/dev/null 2>&1 || { echo "error: $(IDRIS2) not found" >&2; exit 1; }
	$(IDRIS2) --build-dir $(GEN_DIR) --cg refc -o configuration_file_Generate $(GEN_SRC)

# The generator arguments are part of the inputs of project.syryaml.
$(WORK)/manifest.args: FORCE
	@mkdir -p $(WORK)
	@printf '%s\n' '$(MANIFEST_ARGS)' | cmp -s - $@ || printf '%s\n' '$(MANIFEST_ARGS)' > $@

project.syryaml: $(GEN_EXE) $(WORK)/manifest.args
	$(GEN_EXE) $(MANIFEST_ARGS) > $@.tmp || { rm -f $@.tmp; exit 1; }
	@mv $@.tmp $@

manifest: project.syryaml ## Generate project.syryaml (VERSION=x.y.z, GEN_ARGS="--name ...")

manifest-check: $(GEN_EXE) ## Check project.syryaml against the generator and the files it names
	@set -eu; tmp=$$(mktemp); trap 'rm -f "$$tmp"' EXIT; \
	$(GEN_EXE) $(MANIFEST_ARGS) > "$$tmp" 2>/dev/null; \
	problems=0; \
	if [ ! -f project.syryaml ]; then echo "missing    project.syryaml (run: make manifest)"; problems=$$((problems + 1)); \
	elif cmp -s "$$tmp" project.syryaml; then echo "ok         project.syryaml matches the generated manifest"; \
	else echo "differs    project.syryaml"; diff -u project.syryaml "$$tmp" || true; problems=$$((problems + 1)); fi; \
	while IFS=$$'\t' read -r kind path; do \
	  case "$$kind" in \
	    source-dir) if [ -d "$$path" ]; then echo "ok         $$path/"; else echo "missing    $$path/ (source directory)"; problems=$$((problems + 1)); fi ;; \
	    *) if [ -f "$$path" ]; then echo "ok         $$path"; else echo "missing    $$path ($$kind)"; problems=$$((problems + 1)); fi ;; \
	  esac; \
	done < <($(GEN_EXE) --list-files $(MANIFEST_ARGS) 2>/dev/null); \
	if [ $$problems -ne 0 ]; then echo "$$problems problem(s) found."; exit 1; fi; echo "All checks passed."

scaffold: $(GEN_EXE) ## Create the directories and placeholder files that the manifest names
	@set -eu; \
	while IFS=$$'\t' read -r kind path; do \
	  case "$$kind" in \
	    source-dir) if [ -d "$$path" ]; then echo "ok         $$path/"; else mkdir -p "$$path"; echo "create     $$path/"; fi ;; \
	    *) if [ -e "$$path" ]; then echo "ok         $$path"; else mkdir -p "$$(dirname "$$path")"; printf '%s\n' '\ Placeholder created by make scaffold.' > "$$path"; echo "create     $$path"; fi ;; \
	  esac; \
	done < <($(GEN_EXE) --list-files $(MANIFEST_ARGS) 2>/dev/null)

# ---------------------------------------------------------------------------
# Running Forth source in the kernel
# ---------------------------------------------------------------------------

.PHONY: run check-insertion
run: $(KERNEL) ## Run the kernel; FILES="a.4th b.tatatina" inserts source files
	@set -eu; $(SH_LIB); \
	if [ -n '$(FILES)' ]; then \
	  img='$(WORK)/input.img'; make_image "$$img" $(FILES); \
	  echo "inserting: $(FILES)" >&2; qemu_run "$$img"; \
	else qemu_run ''; fi

check-insertion: $(KERNEL) ## Check that an inserted file reaches the kernel intact
	@set -eu; $(SH_LIB); tmp=$$(mktemp -d); trap 'rm -rf "$$tmp"' EXIT; \
	printf '%s\n' '\ round trip' '1 2 + .' > "$$tmp/roundtrip.tatatina"; \
	make_image "$$tmp/in.img" "$$tmp/roundtrip.tatatina"; \
	qemu_run "$$tmp/in.img" > "$$tmp/out" 2>&1 || { cat "$$tmp/out"; exit 1; }; \
	cat "$$tmp/out"; \
	grep -q '1 2 + \.' "$$tmp/out" && echo "insertion round trip: ok"

# ---------------------------------------------------------------------------
# Tests: NAME.tatatina is compared with NAME.expected. Names listed in
# $(TEST_DIR)/XFAIL are known failures; one that passes is an error (XPASS).
# Setup failures (no QEMU, no banner, timeout) are never hidden by XFAIL.
# ---------------------------------------------------------------------------

.PHONY: test test-list
$(WORK)/test/%.status: $(TEST_DIR)/%.tatatina $(KERNEL) FORCE
	@set -eu; $(SH_LIB); run_test '$*'

test: $(STATUS_FILES) ## Run the golden-output tests (VERBOSE=1 shows known-failure diffs)
	@set -eu; \
	if [ -z '$(STATUS_FILES)' ]; then echo "no tests found in $(TEST_DIR)" >&2; exit 1; fi; \
	pass=0; fail=0; xfail=0; xpass=0; \
	for f in $(STATUS_FILES); do \
	  IFS=$$'\t' read -r state name msg < "$$f"; \
	  if [ -n "$$msg" ]; then printf '%-6s %s (%s)\n' "$$state" "$$name" "$$msg"; else printf '%-6s %s\n' "$$state" "$$name"; fi; \
	  case "$$state" in \
	    PASS) pass=$$((pass + 1)) ;; \
	    FAIL) fail=$$((fail + 1)); sed -n '2,$$p' "$$f" | sed 's/^/         | /' ;; \
	    XFAIL) xfail=$$((xfail + 1)); if [ -n '$(VERBOSE)' ]; then sed -n '2,$$p' "$$f" | sed 's/^/         | /'; fi ;; \
	    XPASS) xpass=$$((xpass + 1)) ;; \
	  esac; \
	done; \
	printf '\n%d passed, %d failed, %d expected failures, %d unexpected passes\n' $$pass $$fail $$xfail $$xpass; \
	[ $$fail -eq 0 ] && [ $$xpass -eq 0 ]

test-list: ## List the tests
	@for t in $(TESTS); do echo "$(TEST_DIR)/$$t.tatatina"; done

# ---------------------------------------------------------------------------
# Host check: the tests named in $(TEST_DIR)/HOST are run by a host Forth (gforth)
# and compared with NAME.expected. Unlike "make test" it needs no kernel, so it
# checks the words and the expected output while the interpreter does not exist.
# It says nothing about the kernel. $(HOST_SHIM) stands in for CO-EXECUTE.
# ---------------------------------------------------------------------------

HOST_FORTH   ?= gforth
HOST_SHIM    ?= $(TEST_DIR)/gforth-shim.4th
REQUIRE_HOST ?=

.PHONY: host-check
host-check: ## Run the tests named in test/HOST with gforth (REQUIRE_HOST=1: fail if gforth is missing)
	@set -eu; \
	if ! command -v '$(HOST_FORTH)' >/dev/null 2>&1; then \
	  if [ -n '$(REQUIRE_HOST)' ]; then echo "error: $(HOST_FORTH) not found" >&2; exit 1; fi; \
	  echo "skip: $(HOST_FORTH) not found (REQUIRE_HOST=1 makes this an error)"; exit 0; \
	fi; \
	[ -f '$(TEST_DIR)/HOST' ] || { echo "error: $(TEST_DIR)/HOST not found" >&2; exit 1; }; \
	[ -f '$(HOST_SHIM)' ] || { echo "error: $(HOST_SHIM) not found" >&2; exit 1; }; \
	tmp=$$(mktemp -d); trap 'rm -rf "$$tmp"' EXIT; failed=0; passed=0; \
	for name in $$(sed 's/[#].*//' '$(TEST_DIR)/HOST' | awk 'NF {print $$1}'); do \
	  src='$(TEST_DIR)'/$$name.tatatina; golden='$(TEST_DIR)'/$$name.expected; nf='$(TEST_DIR)'/$$name.needs; \
	  needs=''; if [ -f "$$nf" ]; then needs=$$(sed 's/[#].*//; s/^[[:space:]]*//; s/[[:space:]]*$$//' "$$nf" | awk 'NF'); fi; \
	  : > "$$tmp/$$name.fs"; missing=''; \
	  for f in '$(HOST_SHIM)' $$needs "$$src" "$$golden"; do [ -f "$$f" ] || missing="$$missing $$f"; done; \
	  if [ -n "$$missing" ]; then echo "FAIL   $$name (not found:$$missing)"; failed=$$((failed + 1)); continue; fi; \
	  for f in '$(HOST_SHIM)' $$needs "$$src"; do tr -d '\r' < "$$f" >> "$$tmp/$$name.fs"; printf '\n' >> "$$tmp/$$name.fs"; done; \
	  printf 'bye\n' >> "$$tmp/$$name.fs"; \
	  $(TIMEOUT_PREFIX) '$(HOST_FORTH)' "$$tmp/$$name.fs" < /dev/null 2>&1 | tr -d '\r' | sed 's/[[:space:]]*$$//' > "$$tmp/$$name.actual" || true; \
	  sed 's/[[:space:]]*$$//' "$$golden" > "$$tmp/$$name.golden"; \
	  if diff -u --label "$$name.expected" --label "$$name ($(HOST_FORTH))" "$$tmp/$$name.golden" "$$tmp/$$name.actual"; then \
	    echo "PASS   $$name (host)"; passed=$$((passed + 1)); \
	  else \
	    echo "FAIL   $$name (host): output differs"; failed=$$((failed + 1)); \
	  fi; \
	done; \
	printf '\n%d passed, %d failed (host Forth: %s)\n' $$passed $$failed '$(HOST_FORTH)'; \
	[ $$failed -eq 0 ] && [ $$passed -gt 0 ]

# ---------------------------------------------------------------------------
# Error codes: lib/errors.irundykue must agree with the Idris taxonomy
# ---------------------------------------------------------------------------

ERRORS_FILE ?= lib/errors.irundykue
TAXONOMY    ?= src/Irundykue/Exception/Taxonomy.idr

.PHONY: errors-check
errors-check: ## Check lib/errors.irundykue against src/Irundykue/Exception/Taxonomy.idr
	@set -eu; tmp=$$(mktemp -d); trap 'rm -rf "$$tmp"' EXIT; \
	[ -f '$(ERRORS_FILE)' ] || { echo "error: $(ERRORS_FILE) not found" >&2; exit 1; }; \
	[ -f '$(TAXONOMY)' ] || { echo "error: $(TAXONOMY) not found" >&2; exit 1; }; \
	sed -n -E 's/^ *(-[0-9]+) CONSTANT [A-Z0-9-]+ +\\ ([A-Za-z0-9]+).*$$/\2 \1/p' '$(ERRORS_FILE)' | LC_ALL=C sort > "$$tmp/forth"; \
	{ sed -n -E 's/^classify ([A-Za-z0-9]+) *= (Std|Sys) \(MkCode \((-[0-9]+)\)\)$$/\1 \3/p' '$(TAXONOMY)'; \
	  sed -n -E 's/^tokenCode ([A-Za-z0-9]+) *= MkCode \((-[0-9]+)\)$$/\1 \2/p' '$(TAXONOMY)'; } | LC_ALL=C sort > "$$tmp/idris"; \
	[ -s "$$tmp/idris" ] || { echo "error: no codes found in $(TAXONOMY)" >&2; exit 1; }; \
	[ -s "$$tmp/forth" ] || { echo "error: no constants found in $(ERRORS_FILE)" >&2; exit 1; }; \
	if diff -u --label "$(TAXONOMY) (name code)" --label "$(ERRORS_FILE) (name code)" "$$tmp/idris" "$$tmp/forth"; then \
	  echo "ok: $$(wc -l < "$$tmp/idris" | tr -d ' ') codes agree between $(TAXONOMY) and $(ERRORS_FILE)"; \
	else echo "error: the error codes differ" >&2; exit 1; fi

# ---------------------------------------------------------------------------
# Before merging into main
# ---------------------------------------------------------------------------

.PHONY: premerge
premerge: ## Check what must be right in the repository before merging into main
	@set -u; problems=0; warnings=0; \
	pass() { echo "ok     $$1"; }; \
	fail() { echo "FAIL   $$1"; if [ -n "$${2:-}" ]; then echo "       fix: $$2"; fi; problems=$$((problems + 1)); }; \
	warn() { echo "warn   $$1"; if [ -n "$${2:-}" ]; then echo "       hint: $$2"; fi; warnings=$$((warnings + 1)); }; \
	echo "== files"; \
	for f in LICENSE README.md Makefile '$(GEN_SRC)' irundykue.ipkg build.zig '$(ERRORS_FILE)' docs/EXCEPTIONS.md docs/REFERENCES.md .github/workflows/ci.yml; do \
	  if [ -f "$$f" ]; then pass "$$f exists"; else fail "$$f is missing" "create $$f and add it to git"; fi; \
	done; \
	clash=$$({ git ls-files -c -o --exclude-standard; git ls-files -d; } 2>/dev/null | sort | uniq -u | grep -v '^[.]cache/' | awk '{ n = split($$0, a, "/"); p = ""; for (i = 1; i <= n; i++) { p = (p == "" ? a[i] : p "/" a[i]); k = tolower(p); kind[k] = kind[k] (i < n ? "d" : "f"); if (!((k, p) in seen)) { seen[k, p] = 1; names[k] = names[k] " " p } } } END { for (k in kind) if (kind[k] ~ /d/ && kind[k] ~ /f/ || split(names[k], b, " ") > 1) print names[k] }'); \
	if [ -z "$$clash" ]; then pass "no two paths differ only by case, and none is both a file and a directory"; else fail "paths that clash on a case-insensitive file system (Windows, macOS):" "rename one of them"; echo "$$clash" | sed 's/^/         /'; fi; \
	echo "== helper scripts"; \
	refs=$$(grep -n -E 'forth_file_Inser[t]|configuration_file_Generate\.bas[h]|init\.bas[h]|fix\.bas[h]|bash \.?/?irundyku[e]' README.md Makefile docs/*.md docs/*.dot .github/workflows/*.yml 2>/dev/null || true); \
	if [ -z "$$refs" ]; then pass "no reference to the local helper scripts"; else fail "reference to a local helper script:" "remove the reference; the make targets replace the scripts"; echo "$$refs" | sed 's/^/         /'; fi; \
	echo "== Idris package"; \
	for f in $$(find src -name '*.idr' 2>/dev/null | LC_ALL=C sort); do \
	  m=$$(echo "$$f" | sed 's|^src/||; s|\.idr$$||; s|/|.|g'); re=$$(echo "$$m" | sed 's/\./\\./g'); \
	  if grep -qE "^[[:space:]]*(modules[[:space:]]*=|,)[[:space:]]*$$re[[:space:]]*$$" irundykue.ipkg 2>/dev/null; then pass "irundykue.ipkg lists $$m"; else fail "irundykue.ipkg does not list $$m (CI would not check it)" "add \", $$m\" under modules in irundykue.ipkg"; fi; \
	done; \
	echo "== .gitignore"; \
	for e in /.cache/ /dist/; do if grep -qxF "$$e" .gitignore 2>/dev/null; then pass ".gitignore has $$e"; else fail ".gitignore lacks $$e" "echo $$e >> .gitignore"; fi; done; \
	echo "== CI"; \
	n=$$(grep -cE 'branches:.*main' .github/workflows/ci.yml 2>/dev/null || true); \
	if [ "$${n:-0}" -ge 2 ]; then pass "CI runs on pushes to main and on pull requests against main"; else fail "the CI triggers do not cover main for both push and pull_request" "add main to the branches of push and pull_request in .github/workflows/ci.yml"; fi; \
	for t in $$(sed -n 's/^ *run: make \([a-z-]*\).*$$/\1/p' .github/workflows/ci.yml 2>/dev/null | LC_ALL=C sort -u); do \
	  if grep -q "make $$t" README.md; then pass "README mentions make $$t"; else fail "README does not mention make $$t (used by CI)" "mention make $$t in README.md"; fi; \
	done; \
	echo "== tests"; \
	if [ -f '$(TEST_DIR)/XFAIL' ]; then \
	  for n in $$(sed 's/[#].*//' '$(TEST_DIR)/XFAIL' | awk 'NF {print $$1}'); do \
	    if [ -f "$(TEST_DIR)/$$n.tatatina" ]; then pass "XFAIL entry $$n has a test"; else fail "XFAIL entry $$n has no $(TEST_DIR)/$$n.tatatina" "remove $$n from $(TEST_DIR)/XFAIL or add the test"; fi; \
	  done; \
	fi; \
	for t in $(TEST_DIR)/*.tatatina; do \
	  if [ -f "$${t%.tatatina}.expected" ]; then pass "$$t has an .expected file"; else fail "$$t has no .expected file" "add $${t%.tatatina}.expected"; fi; \
	done; \
	for t in $(TEST_DIR)/*.needs; do \
	  [ -f "$$t" ] || continue; \
	  for p in $$(sed 's/[#].*//' "$$t" | awk 'NF {print $$1}'); do \
	    if [ -f "$$p" ]; then pass "$$t: $$p exists"; else fail "$$t names $$p, which does not exist" "fix the path or remove it from $$t"; fi; \
	  done; \
	done; \
	if [ -f '$(TEST_DIR)/HOST' ]; then \
	  for n in $$(sed 's/[#].*//' '$(TEST_DIR)/HOST' | awk 'NF {print $$1}'); do \
	    if [ -f "$(TEST_DIR)/$$n.tatatina" ] && [ -f "$(TEST_DIR)/$$n.expected" ]; then pass "HOST entry $$n has a test and an .expected file"; else fail "HOST entry $$n has no test or no .expected file" "remove $$n from $(TEST_DIR)/HOST or add the files"; fi; \
	  done; \
	fi; \
	echo "== error codes"; \
	if $(MAKE) --no-print-directory errors-check >/dev/null 2>&1; then pass "errors.irundykue agrees with the taxonomy"; else fail "make errors-check fails" "run make errors-check and make lib/errors.irundykue agree with Taxonomy.idr"; fi; \
	echo "== git"; \
	if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then \
	  for f in LICENSE README.md Makefile '$(GEN_SRC)' '$(ERRORS_FILE)' irundykue.ipkg build.zig .github/workflows/ci.yml; do \
	    if git ls-files --error-unmatch "$$f" >/dev/null 2>&1; then pass "$$f is tracked"; else fail "$$f is not tracked by git" "git add $$f"; fi; \
	  done; \
	  bad=$$(git ls-files | grep -E '^(\.cache|dist|zig-out|\.zig-cache)/|\.(elf|bin|o|ttc|ttm)$$' || true); \
	  if [ -z "$$bad" ]; then pass "no build product is tracked"; else fail "build products are tracked:" "git rm -r --cached the paths below, and ignore them in .gitignore"; echo "$$bad" | sed 's/^/         /'; fi; \
	  b=$$(git ls-files build 2>/dev/null | head -n 5); \
	  if [ -n "$$b" ]; then warn "files under build/ are tracked (host-specific binaries?):" "git rm -r --cached build/ unless these files are meant to be released"; echo "$$b" | sed 's/^/         /'; fi; \
	  crlf=$$(git ls-files --eol | grep 'i/crlf' || true); \
	  if [ -z "$$crlf" ]; then pass "no file is committed with CRLF line endings"; else fail "CRLF line endings in the index:" "convert the files to LF (see .gitattributes) and commit"; echo "$$crlf" | sed 's/^/         /'; fi; \
	  if [ -n "$$(git status --porcelain)" ]; then warn "the working tree has uncommitted or untracked changes"; fi; \
	else warn "not inside a git work tree; the git checks were skipped"; fi; \
	echo; echo "$$problems problem(s), $$warnings warning(s)."; [ "$$problems" -eq 0 ]

# ---------------------------------------------------------------------------
# Release bundle: dist/irundykue-syry-VERSION.tar.gz
# ---------------------------------------------------------------------------

.PHONY: dist
dist: kernel project.syryaml ## Assemble the release bundle in dist/
	@set -eu; \
	[ -f LICENSE ] || { echo "error: LICENSE is required: BSD-3-Clause asks binary distributions to carry it" >&2; exit 1; }; \
	ver=$$(sed -n 's/^version: *//p' project.syryaml | head -n 1); \
	name=irundykue-syry-$$ver; dir=dist/$$name; \
	rm -rf "$$dir" "dist/$$name.tar.gz"; mkdir -p "$$dir"; \
	cp $(KERNEL_BUILT) $(KERNEL_BIN) project.syryaml LICENSE README.md Makefile "$$dir/"; \
	if [ -d '$(TEST_DIR)' ]; then cp -R '$(TEST_DIR)' "$$dir/$(TEST_DIR)"; fi; \
	if [ -d lib ]; then cp -R lib "$$dir/lib"; fi; \
	{ printf '%s\n' '#!/bin/sh' '# Generated by "make dist": run Forth source files in the kernel under QEMU.' \
	    'here=$$(cd "$$(dirname "$$0")" && pwd)' 'files=' 'for f in "$$@"; do' \
	    '  case "$$f" in /*) ;; *) f="$$PWD/$$f" ;; esac' '  files="$$files $$f"' 'done' \
	    'exec make --no-print-directory -C "$$here" run FILES="$$files"'; } > "$$dir/irundykue"; \
	chmod +x "$$dir/irundykue"; \
	( cd "$$dir" && find . -type f ! -name SHA256SUMS | sed 's|^\./||' | LC_ALL=C sort | xargs $(SHA256) > SHA256SUMS ); \
	tar -czf "dist/$$name.tar.gz" -C dist "$$name"; \
	( cd dist && $(SHA256) "$$name.tar.gz" > "$$name.tar.gz.sha256" ); \
	echo "created dist/$$name.tar.gz"

# ---------------------------------------------------------------------------
# Documentation
# ---------------------------------------------------------------------------

.PHONY: diagram
diagram: docs/ARCHITECTURE.svg ## Render docs/ARCHITECTURE.dot with Graphviz

docs/%.svg: docs/%.dot
	@command -v dot >/dev/null 2>&1 || { echo "error: Graphviz (dot) not found" >&2; exit 1; }
	dot -Tsvg $< -o $@

# ---------------------------------------------------------------------------
# Housekeeping
# ---------------------------------------------------------------------------

.PHONY: clean distclean help
clean: ## Remove test results, images and the release bundle
	rm -rf $(WORK) dist

distclean: clean ## Also remove the kernel, the generator and the Zig cache
	rm -rf zig-out .zig-cache $(GEN_DIR)

help: ## Show this help
	@grep -hE '^[a-zA-Z0-9_.-]+:.*## ' $(MAKEFILE_LIST) | sed 's/:[^#]*## /\t/' | awk -F'\t' '{printf "  %-16s %s\n", $$1, $$2}'