#!/bin/bash
# Check upstream versions with scripts/upstream-version.py, bump known packages
# directly and ask the agent only about outdated, unknown or complex ones.

set -uo pipefail
cd "$(dirname "$0")"

# Packages that always go to the agent. Everything else with a single
# non-live ebuild is bumped mechanically (rename, digest, emerge) first and
# only reaches the agent if a step fails.
AI_PKGS=( www-client/chromium dev-python/frida )

# Slow source builds. Agent bumps of these run after every quicker bump and
# group, and before Chromium. They get longer and more agent attempts, and each
# is fixed until it is committed before the run moves on. Every queue is ordered
# by the times in state/timings.tsv; this order is used where there are none.
HEAVY_PKGS=( dev-util/opencode dev-build/bazel dev-util/swc dev-lang/zig app-editors/zed dev-util/codex dev-lang/rust dev-lang/bun app-office/libreoffice www-client/firefox dev-util/electron )

# --- CLI ------------------------------------------------------------------
DRY_RUN=0
PUSH=1
SKIP_CHROMIUM=0
PKG=""
usage() {
    cat <<'EOF'
Usage: bump-ebuilds.sh [options] [package]

Check overlay ebuilds for newer upstream versions and bump them.

Options:
  -n, --dry-run    Report what would change without touching anything
      --push       Push each bump right after its commit (default; rebasing if needed)
      --no-push    Keep commits local
      --skip-chromium  Leave Chromium out, so a long build does not hold up the rest
  -h, --help       Show this help

With no package argument, all overlay packages are checked.
Chromium is always handled last, one slot at a time.
Where a release has replaced an installed 9999 that Portage prefers, the 9999 is
rebuilt after the bumps, and the agent rebases its patches if that fails.
Live runs pull --rebase --autostash from origin/master before checking packages.
With --push each commit is pushed as soon as its emerge has succeeded.
Upstream version sources are listed in scripts/upstream-sources.
Logs are written to ~/bump-work/runs/<run>/ and timings to ~/bump-work/state/.
Quicker packages are bumped first, going by earlier runs. Bumps that do not
finish are moved out to ~/bump-work/state/unfinished/ as patches, so the overlay
is left clean, and the next run puts them back and resumes. A candidate the
agent made no change for is tried again on every run.
EOF
}
for arg in "$@"; do
    case "$arg" in
        -n|--dry-run) DRY_RUN=1 ;;
        --push)       PUSH=1 ;;
        --no-push)    PUSH=0 ;;
        --skip-chromium) SKIP_CHROMIUM=1 ;;
        -h|--help)    usage; exit 0 ;;
        -*)           echo "unknown option: $arg" >&2; usage >&2; exit 2 ;;
        *)            PKG="$arg" ;;
    esac
done

# --- logging --------------------------------------------------------------
# Every run writes a full console log, and appends one line per timed step to
# timings.tsv: run, time, package, step, seconds, exit status, detail.
#
# Where things live:
#   $BUMP_WORK/state/    timings.tsv, kept between runs
#   $BUMP_WORK/runs/     one directory per run (console log, step logs, agent
#                        transcripts); runs older than 30 days are removed
#   $SCRATCH/<package>/  scratch for downloads and checkouts; emptied at the
#                        start and end of a run
# Builds run in /var/tmp/portage with Portage's own temp/build.log. Ebuilds
# being worked on are only uncommitted here during a run: see park_unfinished.
BUMP_WORK=/home/fireburn/bump-work
LOG_DIR="$BUMP_WORK/state"
SCRATCH="$BUMP_WORK/scratch"
RUN_ID="$(date +%Y%m%d-%H%M%S)$([[ "$DRY_RUN" == 1 ]] && echo -dry)"
RUN_DIR="$BUMP_WORK/runs/$RUN_ID"
TIMINGS="$LOG_DIR/timings.tsv"
RUN_LOG="$RUN_DIR/run.log"
mkdir -p "$RUN_DIR" "$SCRATCH" "$LOG_DIR"
if [[ "$DRY_RUN" == 0 ]]; then
    exec 9>"$LOG_DIR/lock"
    flock -n 9 || { echo "another bump-ebuilds run is active" >&2; exit 1; }
fi
[[ -s "$TIMINGS" ]] || printf 'run\ttime\tpackage\tstep\tseconds\tstatus\tdetail\n' >"$TIMINGS"
exec > >(tee -a "$RUN_LOG") 2>&1
RUN_START=$EPOCHREALTIME

log()  { printf '\n\033[1m== %s ==\033[0m\n' "$1"; }
ok()   { printf '   \033[32mok\033[0m    %s\n' "$1"; }
info() { printf '   %s\n' "$1"; }
die()  { echo "ERROR: $*" >&2; exit 1; }

elapsed() { awk -v a="$1" -v b="$EPOCHREALTIME" 'BEGIN { printf "%.1f", b - a }'; }

# record PACKAGE STEP START STATUS [DETAIL]
record() {
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$RUN_ID" "$(date -Is)" "$1" "$2" \
        "$(elapsed "$3")" "$4" "${5:-}" >>"$TIMINGS"
}

# timed PACKAGE STEP COMMAND... -- run COMMAND and record how long it took.
timed() {
    local pkg="$1" step="$2" start=$EPOCHREALTIME rc
    shift 2
    "$@"; rc=$?
    record "$pkg" "$step" "$start" "$rc"
    return "$rc"
}

# Step output (digest, emerge, pkgcheck, ...) goes to a file per step; the
# console gets one status line, and the log tail if the step fails.
STEP_LOGS="$RUN_DIR/steps"
LAST_STEP_LOG=""
mkdir -p "$STEP_LOGS"

# Print a line every few minutes while a long step or agent is running.
# heartbeat_start LABEL [LOGFILE] sets HB_PID; heartbeat_stop ends it.
HB_PID=""
heartbeat_start() {
    local label="$1" alog="${2:-}" t0=$SECONDS parent=$$
    (
        while kill -0 "$parent" 2>/dev/null && sleep 300; do
            last=""
            [[ -n "$alog" ]] && last="$(sed 's/\x1b\[[0-9;]*m//g' "$alog" 2>/dev/null |
                grep -a '^\$ ' | tail -n1 | cut -c1-90)"
            printf '   ...   %s: %dm%s\n' "$label" $(( (SECONDS - t0) / 60 )) "${last:+, last: $last}"
        done
    ) 2>/dev/null &
    HB_PID=$!
}
heartbeat_stop() {
    [[ -n "$HB_PID" ]] || return 0
    pkill -P "$HB_PID" 2>/dev/null
    kill "$HB_PID" 2>/dev/null
    wait "$HB_PID" 2>/dev/null
    HB_PID=""
}

# Seconds a build may go without output or CPU use before it is stopped.
STALL_TIMEOUT="${BUMP_STALL_TIMEOUT:-1200}"
STALL_POLL="${BUMP_STALL_POLL:-30}"
BUILD_PID=""

# CPU seconds used so far by PID and everything below it.
tree_cpu() {
    ps -eo pid=,ppid=,cputimes= | awk -v root="$1" '
        { parent[$1] = $2; cpu[$1] = $3 }
        END {
            for (p in cpu) {
                for (q = p; q in parent && q != root; q = parent[q]);
                if (q == root) sum += cpu[p]
            }
            print sum + 0
        }'
}

# Children first: emerge ignores SIGTERM while a phase is running. sudo is
# needed for what emerge runs as root or as the portage user.
stop_tree() {
    local pid="$1" sig pids
    for sig in TERM KILL; do
        pids="$(ps -eo pid=,ppid= | awk -v root="$pid" '
            { parent[$1] = $2 }
            END { for (p in parent) { for (q = p; q in parent && q != root; q = parent[q]); if (q == root) print p } }' | sort -rn)"
        [[ -n "$pids" ]] || return 0
        sudo -n kill -"$sig" $pids 2>/dev/null || kill -"$sig" $pids 2>/dev/null
        for _ in $(seq 20); do [[ -d "/proc/$pid" ]] || return 0; sleep 0.5; done
    done
}

# run_build LOG COMMAND... -- run a build with no terminal, so that nothing in
# it can wait for an answer, and stop it when it hangs. Output goes to LOG.
# Returns 125 if it was stopped.
run_build() {
    local blog="$1" rc now cpu last_cpu=0 size last_size=-1 active=$SECONDS stalled=0
    shift
    setsid -w "$@" </dev/null >"$blog" 2>&1 &
    BUILD_PID=$!
    while [[ -d "/proc/$BUILD_PID" ]]; do
        for (( now = 0; now < STALL_POLL; now++ )); do
            [[ -d "/proc/$BUILD_PID" ]] || break 2
            sleep 1
        done
        size="$(stat -c %s "$blog")"
        cpu="$(tree_cpu "$BUILD_PID")"
        # An idle emerge uses a little CPU itself.
        if [[ "$size" != "$last_size" ]] || (( cpu > last_cpu + 1 + STALL_POLL / 30 || cpu < last_cpu )); then
            active=$SECONDS
        fi
        last_size="$size" last_cpu="$cpu"
        if (( SECONDS - active >= STALL_TIMEOUT )); then
            stalled=1
            stop_tree "$BUILD_PID"
            echo "ERROR: stopped after $(( (SECONDS - active) / 60 )) minutes without output or CPU use; the last lines above show what it was waiting for" >>"$blog"
            break
        fi
    done
    wait "$BUILD_PID"; rc=$?
    BUILD_PID=""
    (( stalled )) && return 125
    return "$rc"
}

# run_step PACKAGE STEP COMMAND... -- timed, output kept in the step log.
run_step() {
    local pkg="$1" step="$2" start=$EPOCHREALTIME rc slog secs
    shift 2
    slog="$STEP_LOGS/${pkg//\//_}-$step.log"
    LAST_STEP_LOG="$slog"
    heartbeat_start "$pkg $step"
    if [[ "$step" == *emerge ]]; then
        run_build "$slog" "$@"; rc=$?
    else
        "$@" </dev/null >"$slog" 2>&1; rc=$?
    fi
    heartbeat_stop
    record "$pkg" "$step" "$start" "$rc"
    secs="$(elapsed "$start")"
    if (( rc == 0 )); then
        printf '   \033[32mok\033[0m    %-14s %ss\n' "$step" "$secs"
    else
        printf '   \033[31mFAIL\033[0m  %-14s %ss  (%s)\n' "$step" "$secs" "$slog"
        tail -n 12 "$slog" | cut -c1-200 | sed 's/^/         | /'
    fi
    return "$rc"
}

# Rebasing with --autostash and pkgcheck --commits both drop staged renames,
# so keep the caller's staged changes and put them back when we are done.
# Renames are recorded as a delete and an add: a rename whose source this run
# committed away (a Chromium rotation) could not be applied otherwise.
UNFINISHED_STATE="$LOG_DIR/unfinished.tsv"
PARK_DIR="$LOG_DIR/unfinished"
dirty_paths() { git status --porcelain -z --no-renames -uall | tr '\0' '\n' | cut -c4- | sort -u; }
# What was uncommitted before this run belongs to someone else, except what a
# killed run left behind.
DIRTY_AT_START="$RUN_DIR/dirty-at-start"
dirty_paths | awk -F'\t' 'NR == FNR { own[$1]; next } { split($0, p, "/"); if (!((p[1] "/" p[2]) in own)) print }' \
    <(cat "$UNFINISHED_STATE" 2>/dev/null; echo) - >"$DIRTY_AT_START"
OWN_PATHS="$RUN_DIR/own-paths"
: >"$OWN_PATHS"
STAGED="$RUN_DIR/staged.diff"
git diff --cached --binary --no-renames >"$STAGED"
RESTORED=0
restore_index() {
    (( RESTORED )) && return
    local -a skip=()
    local f
    cmp -s "$STAGED" <(git diff --cached --binary --no-renames) && return
    [[ -s "$STAGED" ]] || { RESTORED=1; return; }
    # Paths committed by this run are no longer staged changes.
    if [[ -n "${START_HEAD:-}" ]]; then
        while read -r f; do skip+=(--exclude="$f"); done \
            < <(git diff --name-only --no-renames "$START_HEAD" HEAD)
    fi
    if git reset -q && git apply --cached "${skip[@]}" "$STAGED"; then
        info "restored previously staged changes"
        RESTORED=1
    else
        echo "ERROR: could not restore staged changes; they are saved in $STAGED" >&2
    fi
}

# Rebase onto origin/master if it moved, then push. Called after every commit
# when --push is given, so a later failure cannot hold back finished bumps.
push_commits() {
    [[ "$PUSH" == 1 && "$DRY_RUN" == 0 ]] || return 0
    if run_step - git-fetch git fetch -q origin master &&
       ! git merge-base --is-ancestor FETCH_HEAD HEAD; then
        run_step - git-rebase git pull --rebase --autostash origin master || return 1
        restore_index
    fi
    run_step - git-push git push -q origin master
}

# pkgcheck --commits stashes the work tree and fails on a dirty one (staged
# renames, ignored paths), so scan the committed HEAD in a separate worktree.
PKGCHECK_WT="${XDG_CACHE_HOME:-$HOME/.cache}/bump-ebuilds/pkgcheck-wt"
pkgcheck_head() {
    [[ -e "$PKGCHECK_WT/.git" ]] || {
        mkdir -p "${PKGCHECK_WT%/*}"
        git worktree prune
        git worktree add -q --detach "$PKGCHECK_WT" HEAD || return 1
    }
    git -C "$PKGCHECK_WT" checkout -q --detach "$(git rev-parse HEAD)" &&
        (cd "$PKGCHECK_WT" && pkgcheck scan --commits)
}

if [[ "$DRY_RUN" == 0 ]]; then
    timed - git-fetch git fetch -q origin master || die "git fetch failed"
    if ! git merge-base --is-ancestor FETCH_HEAD HEAD; then
        timed - git-pull git pull --rebase --autostash origin master || {
            echo 'ERROR: initial git pull --rebase --autostash failed' >&2
            exit 1
        }
        if [[ -n "$(git ls-files -u)" ]]; then
            echo 'ERROR: the autostash did not apply cleanly; resolve these, then drop the stash:' >&2
            git ls-files -u | cut -f2 | sort -u >&2
            exit 1
        fi
        restore_index
    fi
fi

mapfile -t ALL_PKGS < <(
    find . -mindepth 3 -maxdepth 3 -name '*.ebuild' -printf '%h\n' |
        sed 's@^./@@' | sort -u
)

if [[ -n "$PKG" ]]; then
    if [[ "$PKG" != */* ]]; then            # accept a bare "claude-code"
        hit=""
        for p in "${ALL_PKGS[@]}"; do
            if [[ "${p##*/}" == "$PKG" ]]; then
                [[ -z "$hit" ]] || { echo "ambiguous package name: $PKG" >&2; exit 2; }
                hit="$p"
            fi
        done
        [[ -n "$hit" ]] || { echo "unknown package: $PKG" >&2; exit 2; }
        PKG="$hit"
    fi
    [[ " ${ALL_PKGS[*]} " == *" $PKG "* ]] || { echo "unknown package: $PKG" >&2; exit 2; }
    WORK=("$PKG")
else
    WORK=("${ALL_PKGS[@]}")
fi

pn_of()      { echo "${1##*/}"; }
in_list() { local item="$1" p; shift; for p; do [[ "$p" == "$item" ]] && return 0; done; return 1; }

package_clean() {
    [[ -z "$(git status --porcelain -- "$1")" ]]
}

# Current non-9999 ebuild file (highest version if there are several).
current_ebuild() {
    local pkg="$1" pn
    pn="$(pn_of "$pkg")"
    ls "$pkg/$pn"-*.ebuild 2>/dev/null | grep -v -- '-9999' | sort -V | tail -n1
}

# Upstream lockfiles (repo-relative) for packages built with npm.eclass.
# Their NPM_PKGS block is regenerated from these on every bump.
npm_lockfiles() {
    case "$1" in
        dev-util/pi)         echo "earendil-works/pi v package-lock.json" ;;
        dev-util/qwen-code)  echo "QwenLM/qwen-code v pnpm-lock.yaml" ;;
        dev-util/opencode)   echo "anomalyco/opencode v bun.lock" ;;
        games-util/heroic)   echo "Heroic-Games-Launcher/HeroicGamesLauncher v pnpm-lock.yaml" ;;
    esac
}

# Lockfile entries that are not registry packages but that the ebuild fetches
# itself (SRC_URI) and rewrites in src_prepare. One regex per line, passed to
# npm-deps.py --allow-skipped. The revision each names must appear in the
# ebuild, so a new pin upstream still stops the bump.
npm_allowed_skips() {
    case "$1" in
        dev-util/opencode) printf '%s\n' '^@solidjs/start@https://pkg\.pr\.new/' '^ghostty-web@github:' ;;
    esac
}

# Registry packages required by the ebuild but not recorded in upstream's
# lockfile. Keep these here so dependency regeneration cannot silently drop them.
npm_extra_pkgs() {
    case "$1" in
        dev-util/qwen-code) echo "node-pty@1.1.0" ;;
    esac
}

# Upstream Cargo.lock (repo-relative) for packages built with cargo.eclass.
# Their CRATES block is regenerated from it on every bump.
cargo_lockfiles() {
    case "$1" in
        dev-util/codex)           echo "openai/codex rust-v codex-rs/Cargo.lock" ;;
        app-editors/zed)          echo "zed-industries/zed v Cargo.lock" ;;
        dev-util/oxc-parser)      echo "oxc-project/oxc crates_v Cargo.lock" ;;
        dev-util/oxc-resolver)    echo "oxc-project/oxc-resolver v Cargo.lock" ;;
        dev-util/rolldown)        echo "rolldown/rolldown v Cargo.lock" ;;
        dev-util/swc)             echo "swc-project/swc v Cargo.lock" ;;
        dev-util/unrs-resolver)   echo "unrs/unrs-resolver v Cargo.lock" ;;
    esac
}

# Regenerate CRATES for a new PV. Complex Rust packages are handled by the agent.
update_crates() {
    local pkg="$1" pv="$2" ebuild="$3" spec repo prefix f tmp
    spec="$(cargo_lockfiles "$pkg")"
    [[ -n "$spec" ]] || return 0
    set -- $spec; repo="$1"; prefix="$2"; f="$3"
    tmp="$(mktemp -d)"
    if ! curl -fsSL "https://raw.githubusercontent.com/$repo/$prefix$pv/$f" -o "$tmp/Cargo.lock"; then
        rm -rf "$tmp"
        echo "ERROR: cannot fetch $f for $pkg $pv" >&2
        return 1
    fi
    ./scripts/cargo-crates.py "$tmp/Cargo.lock" --ebuild "$ebuild" || { rm -rf "$tmp"; return 1; }
    rm -rf "$tmp"
}

# Regenerate NPM_PKGS (and ESBUILD_SLOT, if the ebuild pins one) for a new PV.
update_npm_pkgs() {
    local pkg="$1" pv="$2" ebuild="$3" spec repo prefix tmp f lock=() extras=() esb
    spec="$(npm_lockfiles "$pkg")"
    [[ -n "$spec" ]] || return 0
    read -r repo prefix f <<<"$spec"
    tmp="$(mktemp -d)"
    for f in ${spec#* * }; do
        mkdir -p "$tmp/$(dirname "$f")"
        curl -fsSL "https://raw.githubusercontent.com/$repo/$prefix$pv/$f" -o "$tmp/$f" ||
            { rm -rf "$tmp"; echo "ERROR: cannot fetch $f for $pkg $pv" >&2; return 1; }
        lock+=("$tmp/$f")
    done
    read -r -a extras <<<"$(npm_extra_pkgs "$pkg")"
    if (( ${#extras[@]} )); then
        mkdir -p "$tmp/extras"
        npm install --package-lock-only --ignore-scripts --prefix "$tmp/extras" \
            "${extras[@]}" >/dev/null || { rm -rf "$tmp"; return 1; }
        lock+=("$tmp/extras/package-lock.json")
    fi
    local -a allow=() ; local re log="$tmp/npm-deps.log" s rev
    while read -r re; do [[ -n "$re" ]] && allow+=( --allow-skipped "$re" ); done < <(npm_allowed_skips "$pkg")
    ./scripts/npm-deps.py "${lock[@]}" --strict "${allow[@]}" --ebuild "$ebuild" 2> >(tee "$log" >&2) ||
        { rm -rf "$tmp"; return 1; }
    while read -r s; do
        rev="${s##*[@#]}"; rev="${rev%%:*}"
        grep -q -- "$rev" "$ebuild" ||
            { echo "ERROR: $pkg $pv pins $s, which the ebuild does not carry; update its revisions" >&2; rm -rf "$tmp"; return 1; }
    done < <(grep -a '^skipped ' "$log" | sed 's/^skipped //')

    if grep -q '^ESBUILD_SLOT=' "$ebuild" && [[ "${lock[0]}" == *package-lock.json ]]; then
        esb="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["packages"]["node_modules/esbuild"]["version"])' "${lock[0]}")"
        sed -i "s/^ESBUILD_SLOT=.*/ESBUILD_SLOT=\"$esb\"/" "$ebuild"
        if ! ls dev-util/esbuild/esbuild-"$esb".ebuild >/dev/null 2>&1; then
            echo "ERROR: $pkg $pv needs dev-util/esbuild:$esb, which has no ebuild yet" >&2
            rm -rf "$tmp"
            return 1
        fi
    fi
    rm -rf "$tmp"
}

# The one upstream artifact that gates a bump (HEAD-checked before we start).
readiness_url() {
    local pkg="$1" pv="$2"
    case "$pkg" in
        dev-util/claude-code)
            echo "https://storage.googleapis.com/claude-code-dist-86c565f3-f756-42ad-8dfa-d59b1c096819/claude-code-releases/$pv/linux-x64/claude" ;;
        dev-util/antigravity-cli)
            echo "https://github.com/google-antigravity/antigravity-cli/releases/download/$pv/agy_cli_linux_x64.tar.gz" ;;
        dev-util/opencode)
            echo "https://github.com/anomalyco/opencode/archive/refs/tags/v$pv.tar.gz" ;;
        dev-util/qwen-code)
            echo "https://github.com/QwenLM/qwen-code/archive/refs/tags/v$pv.tar.gz" ;;
        dev-util/pi)
            echo "https://registry.npmjs.org/@earendil-works/pi-ai/-/pi-ai-$pv.tgz" ;;
        dev-util/codex)
            echo "https://github.com/openai/codex/archive/rust-v$pv.tar.gz" ;;
        app-editors/zed)
            echo "https://github.com/zed-industries/zed/archive/refs/tags/v$pv.tar.gz" ;;
        games-util/heroic)
            echo "https://github.com/Heroic-Games-Launcher/HeroicGamesLauncher/archive/refs/tags/v$pv.tar.gz" ;;
    esac
}

# HTTP status for a URL via HEAD (follows redirects); "000" on network failure.
http_code() {
    local code
    code="$(curl -sIL -o /dev/null -w '%{http_code}' --max-time 30 "$1" 2>/dev/null)" || code=000
    printf '%s' "${code:-000}"
}

# Run --version on the package's installed commands; one must succeed.
smoke_test() {
    local bin found=0
    case "$1" in
        games-util/heroic) info "smoke test: heroic is GUI only; skipped"; return 0 ;;
    esac
    while read -r bin; do
        found=1
        if timeout 60 "$bin" --version </dev/null >/dev/null 2>&1; then
            info "smoke test: $bin --version ok"
            return 0
        fi
    done < <(qlist -e "$1" | grep -E '^/(usr/s?bin|opt/bin)/[^/]+$')
    (( found )) || { info "smoke test: $1 installs no commands; skipped"; return 0; }
    echo "ERROR: no command from $1 ran with --version" >&2
    return 1
}

# --- bump implementations -------------------------------------------------
# Undo a partially-applied simple bump (rename + Manifest).
revert_bump() {
    local pkg="$1" oldf="$2" newf="$3"
    git mv -f "$newf" "$oldf" 2>/dev/null || true
    git restore --staged --worktree -- "$pkg" 2>/dev/null || true
}

# While the quick mechanical bumps run, a failure is put back and queued so the
# remaining renames are not held up; the agent takes the queue afterwards.
DEFER=0
DEFERRED=()
retry_with_agent() {
    local pkg="$1" old="$2" new="$3" oldf="$4" newf="$5" reason="$6" result
    revert_bump "$pkg" "$oldf" "$newf"
    if ! package_clean "$pkg"; then
        echo "ERROR: could not restore $pkg after $reason" >&2
        return 2
    fi
    if (( DEFER )); then
        info "$reason; deferred until the quick bumps are done"
        DEFERRED+=("$pkg$SEP" "retry$SEP$old$SEP$new$SEP$SEP$SEP$SEP" "automatic attempt: $reason${LAST_STEP_LOG:+; output of the failed step is in $LAST_STEP_LOG}")
        return 3
    fi
    info "$reason; asking agent to inspect and fix it"
    bump_agent "$pkg" "$old" "$new" "automatic attempt: $reason${LAST_STEP_LOG:+; output of the failed step is in $LAST_STEP_LOG}"
    result=$?
    [[ "$result" == 1 ]] && return 2
    return "$result"
}

# pin_submodules EBUILD REPO TAG VAR=PATH... -- set each VAR to the commit REPO
# has at the submodule PATH in TAG.
pin_submodules() {
    local ebuild="$1" repo="$2" tag="$3" pin sha
    shift 3
    for pin in "$@"; do
        sha="$(curl -fsSL "https://api.github.com/repos/$repo/contents/${pin#*=}?ref=$tag" |
               python3 -c 'import json, sys; d = json.load(sys.stdin); print(d["sha"] if d["type"] == "submodule" else "")' 2>/dev/null)"
        [[ "$sha" =~ ^[0-9a-f]{40}$ ]] || { echo "ERROR: no submodule ${pin#*=} in $repo $tag" >&2; return 1; }
        grep -q "^${pin%%=*}=" "$ebuild" || { echo "ERROR: $ebuild does not set ${pin%%=*}" >&2; return 1; }
        sed -i "s/^${pin%%=*}=.*/${pin%%=*}=\"$sha\"/" "$ebuild"
        echo "${pin#*=} $sha"
    done
}

# Revisions the ebuild pins by hand next to PV: the tag's commit and the
# submodule it needs. Looked up from upstream so the Manifest step can fetch.
# A stale pin usually still builds, so a package that has one belongs here.
update_pins() {
    local pkg="$1" pv="$2" ebuild="$3" tag commit ggml
    case "$pkg" in
        app-emulation/proton-ge-custom)
            scripts/proton-trees.py "$ebuild" "$pv" || return 1 ;;
        dev-python/frida)
            pin_submodules "$ebuild" frida/frida-python "$pv" FRIDA_BINDGEN_REV=frida-bindgen ;;
        dev-util/DirectXShaderCompiler)
            pin_submodules "$ebuild" microsoft/DirectXShaderCompiler "v$pv" \
                SPIRV_HEADERS_COMMIT=external/SPIRV-Headers SPIRV_TOOLS_COMMIT=external/SPIRV-Tools \
                DIRECTX_HEADERS_COMMIT=external/DirectX-Headers ;;
        games-util/comet)
            pin_submodules "$ebuild" imLinguin/comet "v$pv" PROTO_COMMIT=proto ;;
        games-util/gogdl)
            pin_submodules "$ebuild" Heroic-Games-Launcher/heroic-gogdl "v$pv" XDELTA_COMMIT=xdelta3 ;;
        sci-misc/stable-diffusion-cpp)
            tag="$(git ls-remote --tags https://github.com/leejet/stable-diffusion.cpp "refs/tags/master-$pv-*" |
                   awk -F/ '$3 !~ /\^\{\}$/ { print $3; exit }')"
            [[ -n "$tag" ]] || { echo "ERROR: no master-$pv-* tag in stable-diffusion.cpp" >&2; return 1; }
            commit="${tag##*-}"
            ggml="$(curl -fsSL "https://api.github.com/repos/leejet/stable-diffusion.cpp/contents/ggml?ref=$tag" |
                    python3 -c 'import json, sys; print(json.load(sys.stdin)["sha"])')" || return 1
            sed -i -e "s/^\(\s*\)MY_COMMIT=.*/\1MY_COMMIT=\"$commit\"/" \
                   -e "s/^\(\s*\)GGML_COMMIT=.*/\1GGML_COMMIT=\"$ggml\"/" "$ebuild" ;;
    esac
}

# Simple bump: rename + Manifest refresh. Returns 0 on success, 2 on failure.
bump_simple() {
    local pkg="$1" old="$2" new="$3"
    local pn oldf newf
    pn="$(pn_of "$pkg")"; oldf="$(current_ebuild "$pkg")"; newf="$pkg/$pn-$new.ebuild"

    # A pinned old version needs package-specific review. Dependency entries
    # such as name@1.2.3 in NPM_PKGS or CRATES may share it by coincidence.
    if grep -qP "(?<![@\\w.-])\Q$old\E(?![\\w.])" "$oldf"; then
        info "$oldf contains a literal '$old'; asking agent"
        bump_agent "$pkg" "$old" "$new" "the ebuild contains the literal old version"
        return $?
    fi
    if [[ "$DRY_RUN" == 1 ]]; then
        info "[dry-run] would bump and emerge $pkg $old -> $new"
        return 0
    fi

    git mv "$oldf" "$newf" || { echo "ERROR: git mv failed for $pkg" >&2; return 1; }
    python3 - "$newf" <<'PY'
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
text = path.read_text()

def testing_keywords(match):
    keywords = [flag if flag.startswith(("~", "-")) else "~" + flag
                for flag in match.group(1).split()]
    return 'KEYWORDS="' + ' '.join(keywords) + '"'

path.write_text(re.sub(r'^KEYWORDS="([^"]*)"', testing_keywords, text, flags=re.M))
PY
    # Patches named after the version follow the ebuild; the emerge shows
    # whether they still apply.
    local pf
    for pf in "$pkg"/files/*"-$old"[-.]*; do
        [[ -e "$pf" ]] && git mv "$pf" "${pf/-$old/-$new}"
    done
    if ! run_step "$pkg" pins update_pins "$pkg" "$new" "$newf"; then
        retry_with_agent "$pkg" "$old" "$new" "$oldf" "$newf" "updating the pinned revisions failed"
        return $?
    fi
    # Regeneration is skipped for packages without a lockfile, so only the
    # ones that need it show up as steps.
    if [[ -n "$(npm_lockfiles "$pkg")" ]] &&
       ! run_step "$pkg" npm-deps update_npm_pkgs "$pkg" "$new" "$newf"; then
        retry_with_agent "$pkg" "$old" "$new" "$oldf" "$newf" "dependency regeneration failed"
        return $?
    fi
    if [[ -n "$(cargo_lockfiles "$pkg")" ]] &&
       ! run_step "$pkg" cargo-crates update_crates "$pkg" "$new" "$newf"; then
        retry_with_agent "$pkg" "$old" "$new" "$oldf" "$newf" "Rust dependency regeneration failed"
        return $?
    fi
    # One step: digest fetches the distfiles, manifest writes the file.
    if ! run_step "$pkg" manifest ebuild "$newf" manifest; then
        retry_with_agent "$pkg" "$old" "$new" "$oldf" "$newf" "ebuild manifest failed"
        return $?
    fi
    local -a emerge_cmd=( env PORTAGE_TMPDIR=/var/tmp emerge )
    (( EUID == 0 )) || emerge_cmd=( sudo -n env PORTAGE_TMPDIR=/var/tmp emerge )
    if ! run_step "$pkg" emerge "${emerge_cmd[@]}" -1 "=$pkg-$new"; then
        retry_with_agent "$pkg" "$old" "$new" "$oldf" "$newf" "emerge failed"
        return $?
    fi
    if ! run_step "$pkg" smoke-test smoke_test "$pkg"; then
        retry_with_agent "$pkg" "$old" "$new" "$oldf" "$newf" "smoke test failed after emerge"
        return $?
    fi
    if ! run_step "$pkg" pkgcheck pkgcheck scan --repo FireBurn "$pkg"; then
        echo "ERROR: pkgcheck failed for $pkg $new" >&2
        leave_package "$pkg"
        return 2
    fi
    git add "$pkg"
    git diff --cached --check -- "$pkg" || { leave_package "$pkg"; return 2; }
    git commit -q --only -m "$pkg: bump to $new" -- "$pkg" || { echo "ERROR: commit failed for $pkg" >&2; return 2; }
    if ! run_step "$pkg" pkgcheck-commits pkgcheck_head; then
        git reset -q --soft HEAD~1
        echo "ERROR: pkgcheck --commits failed for $pkg $new" >&2
        leave_package "$pkg"
        return 2
    fi
    info "bumped $pkg $old -> $new"
    clear_workdir "$pkg"
    return 0
}

AGENT_RULES="Never add or install a beta, rc or nightly Rust toolchain; build with a released stable Rust and patch the package to suit, or leave it unbumped. Ship what upstream ships: do not disable or skip a feature to make a bump pass, and if the new version needs a build dependency that neither Gentoo nor this overlay has, package it here from source. If you cannot finish, or learn something the next bump needs, record it briefly in scripts/bump-hints/<category>_<package>.md: what failed, what you tried and what to do next. Change files only in this overlay: never edit, patch or add anything under /var/db/repos (the Gentoo tree or any other repository), with or without sudo; if Gentoo's tree is in the way (a masked flag, an old eclass or dependency), fix it here with a profile entry, an eclass or a copy of the package, or report it. If you cannot finish, leave your work uncommitted; the caller saves it and takes it out of the overlay. Builds run in Portage's default /var/tmp/portage; never set PORTAGE_TMPDIR. Read build failures in Portage's own /var/tmp/portage/<category>/<package>-<version>/temp/build.log and do not copy build logs elsewhere. Put downloads, unpacked sources and checkouts in $SCRATCH/<package name>/ and nowhere else outside the overlay (not /tmp); the caller empties it. Start long builds detached with their console output sent to /dev/null and block on the process until it ends. After fixing a failed build, resume with ebuild <ebuild> compile, and when the phases pass finish with sudo ebuild <ebuild> install qmerge clean, which installs the finished work directory without another full build and then removes it; use a clean emerge only when the fix requires a fresh build. Remove the package's directory under /var/tmp/portage as soon as it is installed or you give up on it: /var/tmp/portage is RAM, and a leftover directory makes the packages after it fail their space check. Keep it only while a failure is still being fixed, so the fix can resume from the failed phase. Keep one ebuild per package: rename the old ebuild to the new version (git mv) instead of adding one beside it, unless the package is slotted and the versions are in different slots. Live 9999 ebuilds stay. Record how to find upstream versions: if a package's entry in scripts/upstream-sources is missing, wrong or could not be checked, add or fix it using the methods documented at the top of that file, and add an @group when other ebuilds in this overlay share the same pattern. Leave scripts/upstream-sources and scripts/bump-hints uncommitted; the caller commits them. Run a normal emerge -1 of each new package and a relevant smoke test, then pkgcheck scan --repo FireBurn --commits. Commit only if emerge installed successfully and checks pass, one commit per package, using git commit --only -- <package paths> so changes already staged by someone else stay out of the commit. Leave a package unchanged and report why if there is no safe bump. Do not push."

# Token counts of opencode sessions in this directory since START_MS, for the log.
agent_usage() {
    command -v sqlite3 >/dev/null || return 0
    sqlite3 -readonly "$HOME/.local/share/opencode/opencode.db" \
        "select 'in=' || cast(total(tokens_input) as int) || ' out=' || cast(total(tokens_output) as int)
                || ' reasoning=' || cast(total(tokens_reasoning) as int)
         from session_v2 where directory = '$PWD' and time_created >= $1" 2>/dev/null
}

# Portage removes the work directory of a package it merges itself, but not
# one finished with ebuild ... qmerge or one that failed. In the RAM-backed
# /var/tmp/portage those pile up until the next package fails its space check,
# so a package's directories go once it is done with. A build that is still
# running keeps its directory. With "save", the build log is copied into the
# run's logs first, as a failed build's log is what someone will want to read.
clear_workdir() {
    local pkg="$1" save="${2:-}" cat pn pid dir
    cat="${pkg%/*}"; pn="$(pn_of "$pkg")"
    for pid in $(portage_jobs); do
        tr '\0' ' ' <"/proc/$pid/cmdline" 2>/dev/null | grep -q -- "$pn" && return 0
    done
    for dir in /var/tmp/portage/"$cat"/"$pn"-[0-9]* "$PREP_TMPDIR"/portage/"$cat"/"$pn"-[0-9]*; do
        [[ -d "$dir" ]] || continue
        [[ -n "$save" && -f "$dir/temp/build.log" ]] &&
            cp "$dir/temp/build.log" "$RUN_DIR/build-${pkg//\//_}.log" 2>/dev/null
        sudo -n rm -rf -- "$dir"
    done
}

# Unfinished work is noted in UNFINISHED_STATE so that the next run carries on
# with it, and is moved out of the overlay when this one ends. Dirty packages
# that are not listed there are someone else's and are left alone.
mark_unfinished() {
    forget_unfinished "$1"
    printf '%s\t%s\n' "$1" "$RUN_DIR" >>"$UNFINISHED_STATE"
}
forget_unfinished() {
    [[ -f "$UNFINISHED_STATE" ]] || return 0
    awk -F'\t' -v p="$1" '$1 != p' "$UNFINISHED_STATE" >"$UNFINISHED_STATE.new"
    mv "$UNFINISHED_STATE.new" "$UNFINISHED_STATE"
}
unfinished_run() {
    awk -F'\t' -v p="$1" '$1 == p { print $2 }' "$UNFINISHED_STATE" 2>/dev/null
}
UNFINISHED=()
leave_package() {
    clear_workdir "$1" save
    forget_unfinished "$1"
    package_clean "$1" && return 0
    mark_unfinished "$1"
    in_list "$1" "${UNFINISHED[@]}" || UNFINISHED+=("$1")
    info "$1 is unfinished; the next run resumes it"
}

# Note what an agent changed outside the package it was given, such as a new
# dependency or an eclass. Only package, eclass and profile paths count.
AGENT_BEFORE=""
note_agent_paths() {
    [[ -n "$AGENT_BEFORE" ]] || return 0
    comm -13 "$AGENT_BEFORE" <(dirty_paths) |
        grep -E '^(([^/.]+-[^/]+|virtual)/[^/]+/|eclass/|profiles/)' >>"$OWN_PATHS"
    AGENT_BEFORE=""
}

# Commit what was recorded in scripts/ for later bumps.
commit_notes() {
    local -a paths=()
    [[ "$DRY_RUN" == 0 ]] || return 0
    mapfile -t paths < <(dirty_paths | grep -E '^scripts/(upstream-sources$|bump-hints/)' |
        grep -vxFf "$DIRTY_AT_START")
    (( ${#paths[@]} )) || return 0
    git add -A -- "${paths[@]}" &&
        git commit -q --only -m "scripts: Update bump notes for $1" -- "${paths[@]}" &&
        changed=1 && info "committed the bump notes for $1"
}

# Move this run's uncommitted work out of the overlay, one patch per package.
# Nothing is removed until its patch is known to apply to HEAD again.
park_unfinished() {
    local key out f idx="$RUN_DIR/park-index"
    local -a pkgs=("${UNFINISHED[@]}") paths live
    [[ -n "$CURRENT_PKG" ]] && pkgs+=("$CURRENT_PKG")
    [[ -n "${Q_CHROMIUM[*]:-}" ]] && pkgs+=("$CHROMIUM")
    note_agent_paths
    for f in "${pkgs[@]}"; do dirty_paths | grep -F -- "$f/" | grep "^$f/" >>"$OWN_PATHS"; done
    dirty_paths | grep -xFf "$OWN_PATHS" | grep -vxFf "$DIRTY_AT_START" >"$RUN_DIR/park-paths"
    [[ -s "$RUN_DIR/park-paths" ]] || return 0
    mkdir -p "$PARK_DIR"
    log "unfinished work moved to $PARK_DIR; the next run resumes it"
    while read -r key; do
        mapfile -t paths < <(awk -v k="$key" 'BEGIN { FS = "/" } ($1 "/" $2) == k' "$RUN_DIR/park-paths")
        live=()
        for f in "${paths[@]}"; do
            if [[ -e "$f" || -L "$f" ]] || git cat-file -e "HEAD:$f" 2>/dev/null; then live+=("$f"); fi
        done
        out="$PARK_DIR/${key//\//_}.patch"
        rm -f "$idx"
        if (( ${#live[@]} )); then
            if ! { GIT_INDEX_FILE="$idx" git read-tree HEAD &&
                   GIT_INDEX_FILE="$idx" git add -A -- "${live[@]}" &&
                   GIT_INDEX_FILE="$idx" git diff --cached --binary --no-renames HEAD >"$out" && [[ -s "$out" ]] &&
                   GIT_INDEX_FILE="$idx" git read-tree HEAD &&
                   GIT_INDEX_FILE="$idx" git apply --cached --check "$out"; }; then
                echo "ERROR: could not save $key; it is left uncommitted in the overlay" >&2
                rm -f "$out"
                continue
            fi
        fi
        git reset -q -- "${paths[@]}"
        for f in "${paths[@]}"; do
            if git cat-file -e "HEAD:$f" 2>/dev/null; then
                git checkout -q HEAD -- "$f"
            else
                rm -f -- "$f"
                rmdir -p --ignore-fail-on-non-empty -- "${f%/*}" 2>/dev/null
            fi
        done
        [[ -z "$(unfinished_run "$key")" ]] && git cat-file -e "HEAD:$key/metadata.xml" 2>/dev/null && mark_unfinished "$key"
        info "$key"
    done < <(cut -d/ -f1,2 "$RUN_DIR/park-paths" | sort -u)
    rm -f "$idx"
}

# Agents have root through sudo, and one once edited a Gentoo profile to get a
# build through. Only a sync may change that tree, so anything else is undone.
GENTOO_TREE="$(portageq get_repo_path / gentoo)"
gentoo_state() { git -C "$GENTOO_TREE" status --porcelain 2>/dev/null; }
check_gentoo_tree() {
    local before="$1" saved="$RUN_DIR/gentoo-tree-$2.diff" f
    [[ "$(gentoo_state)" == "$before" ]] && return 0
    if [[ -e "$GENTOO_TREE/.git/index.lock" ]]; then
        info "$GENTOO_TREE is being synced; not checked"
        return 0
    fi
    git -C "$GENTOO_TREE" diff --binary HEAD >"$saved"
    echo "ERROR: the agent for $2 changed $GENTOO_TREE; the change is saved in $saved" >&2
    failed+=("$2: its agent changed $GENTOO_TREE")
    gentoo_state | grep -vxFf <(echo "$before") | sed 's/^/         /' >&2
    if [[ -z "$before" ]]; then
        local -a root=(); (( EUID == 0 )) || root=( sudo -n )
        "${root[@]}" git -c safe.directory='*' -C "$GENTOO_TREE" restore --staged --worktree --source=HEAD -- . &&
            info "restored $GENTOO_TREE; new files, if any, are left for you to look at"
    fi
    return 1
}

# Scratch files and Portage work directories are removed at the start and end
# of a run. Portage directories are left alone while any build is running, and
# Chromium's are kept while a rotation is waiting to be resumed.
CURRENT_PKG=""
AGENT_SESSION=""
cleanup() {
    trap - EXIT
    heartbeat_stop
    [[ -n "$BUILD_PID" ]] && stop_tree "$BUILD_PID"
    # opencode run attaches to the opencode service; killing it leaves the
    # session running there and competing for the model server.
    [[ -n "$AGENT_SESSION" ]] && timeout 60 opencode session delete "$AGENT_SESSION" >/dev/null 2>&1
    [[ "$DRY_RUN" == 1 ]] && return
    restore_index
    sudo -n find "$SCRATCH" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null
    if [[ -z "$(portage_jobs)" ]]; then
        local keep="^$"
        package_clean "$CHROMIUM" || keep="/var/tmp/portage/${CHROMIUM%/*}/${CHROMIUM#*/}-|portage-tmp/portage/${CHROMIUM%/*}/${CHROMIUM#*/}-"
        sudo -n rm -rf /var/tmp/portage/portage
        find /var/tmp/portage "$HOME/portage-tmp/portage" -mindepth 2 -maxdepth 2 -type d -name '*-[0-9]*' 2>/dev/null |
            grep -Ev "$keep" | xargs -r sudo -n rm -rf
    fi
    commit_notes "${CURRENT_PKG:-this run}"
    park_unfinished
    find "$BUMP_WORK/runs" -mindepth 1 -maxdepth 1 -mtime +30 -exec rm -rf {} + 2>/dev/null
}
trap cleanup EXIT
trap 'exit 130' INT TERM HUP

# Whether the agent's model server answers. Checked before every agent run
# because it can crash mid-run; once it stays down it is not waited for again.
AGENT_UP=""
HANDOFF=()
agent_url() {
    python3 -c 'import json, os
c = json.load(open(os.path.expanduser("~/.config/opencode/opencode.json")))
prov = c["model"].split("/")[0]
print(c["provider"][prov]["options"]["baseURL"].removesuffix("/v1"))' 2>/dev/null
}

# Wait up to ten minutes for the model server to answer.
agent_available_force() {
    local i url
    url="$(agent_url)"
    [[ -z "$url" ]] && return 0
    for i in $(seq 20); do
        curl -sf -m 10 "$url/health" >/dev/null && return 0
        sleep 30
    done
    return 1
}

agent_available() {
    local url
    url="$(agent_url)"
    [[ -z "$url" ]] || curl -sf -m 10 "$url/health" >/dev/null && return 0
    [[ "$AGENT_UP" == 0 ]] && return 1
    agent_available_force && return 0
    echo "ERROR: the agent's model server at $url is not answering; the prompts are written to $RUN_DIR/handoff/ for someone else to work through" >&2
    AGENT_UP=0
    return 1
}

# PIDs of Portage builds that are running now.
portage_jobs() { pgrep -f 'python-exec/[^/]+/(emerge|ebuild) ' | sort; }

# run_agent LABEL PROMPT -- returns opencode's status; output goes to its own log too.
# The model sometimes ends its turn to wait for a build it started in the
# background, which ends the run and leaves the build unattended. When that
# happens, wait for the build here and hand the result back to the same session.
# Seconds an agent run may take. Quick packages should finish in well under an
# hour; a run that wanders is stopped so the queue (and Chromium) can move on.
agent_timeout() {
    set -- "${1%-9999}"
    case "$1" in
        www-client/chromium*|dev-util/electron) echo 28800 ;;
        dev-lang/rust|*rocm*) echo 14400 ;;
        sci-misc/llama-cpp) echo 10800 ;;
        *) in_list "$1" "${HEAVY_PKGS[@]}" && echo 10800 || echo 2700 ;;
    esac
}

run_agent() {
    local label="$1" prompt="$2" alog start start_ms rc round=0 session before
    if ! agent_available; then
        mkdir -p "$RUN_DIR/handoff"
        printf '%s\n' "$prompt" >"$RUN_DIR/handoff/${label//\//_}.txt"
        HANDOFF+=("$label")
        return 2
    fi
    alog="$RUN_DIR/agent-${label//\//_}.log"
    session="ses_bump${RUN_ID//[^0-9]/}${label//[^A-Za-z0-9]/}"
    before="$(portage_jobs)"
    local tree; tree="$(gentoo_state)"
    AGENT_BEFORE="$RUN_DIR/dirty-before-${label//\//_}"
    dirty_paths >"$AGENT_BEFORE"
    start=$EPOCHREALTIME
    start_ms=$(date +%s%3N)
    info "agent started; transcript: $alog"
    AGENT_SESSION="$session"
    heartbeat_start "agent $label" "$alog"
    timeout -k 30 "$(agent_timeout "$label")" opencode run --agent ebuild-bumper --session "$session" "$prompt" </dev/null >"$alog" 2>&1
    rc=$?
    (( rc == 124 )) && echo "ERROR: agent for $label hit its time limit" >&2
    while (( round < 4 )) && [[ -n "$(comm -13 <(echo "$before") <(portage_jobs))" ]]; do
        round=$((round + 1))
        info "agent ended its turn with a build still running; waiting for it (round $round)"
        while [[ -n "$(comm -13 <(echo "$before") <(portage_jobs))" ]]; do sleep 30; done
        opencode run --agent ebuild-bumper --session "$session" "The build you started has finished. Read the end of its log and Portage's build.log, then carry on with the task: fix any failure and resume, run the smoke test and pkgcheck, and commit as instructed. Do not end your turn while a job is running." </dev/null >>"$alog" 2>&1
        rc=$?
    done
    # The model server sometimes drops the connection or crashes (std::bad_alloc)
    # mid-task. The session keeps its context, so ask it to carry on.
    local retry=0
    while (( rc != 0 && rc != 124 && retry < 3 )) &&
          sed 's/\x1b\[[0-9;]*m//g' "$alog" | tail -n 8 | grep -aqiE 'bad_alloc|ECONNRESET|ECONNREFUSED|socket hang up|fetch failed|connection (error|closed|reset)|terminated|overloaded'; do
        retry=$((retry + 1))
        info "agent stopped on a model server error; resuming its session (retry $retry)"
        agent_available_force || break
        timeout -k 30 "$(agent_timeout "$label")" opencode run --agent ebuild-bumper --session "$session" "The previous turn was cut off by a model server error. Carry on from the current state of the work directory and overlay; do not start over. Check what is already done with git status and the build log, then finish the task as instructed. Do not end your turn while a job is running." </dev/null >>"$alog" 2>&1
        rc=$?
    done
    heartbeat_stop
    AGENT_SESSION=""
    note_agent_paths
    check_gentoo_tree "$tree" "${label//\//_}"
    record "$label" agent "$start" "$rc" "$(agent_usage "$start_ms")"
    printf '   %s  agent          %ss  %s\n' "$( ((rc)) && echo FAIL || echo ok )" \
        "$(elapsed "$start")" "$(agent_usage "$start_ms")"
    return "$rc"
}

# Extra context for the agent: the package's hints file and its last bump.
agent_context() {
    local pkg="$1" hints="scripts/bump-hints/${1//\//_}.md" last
    [[ -f "$hints" ]] && printf 'Read %s first; it lists this package'"'"'s pitfalls and coupled files. ' "$hints"
    last="$(git log -1 --format=%h -i --grep='bump\|update\|add' -- "$pkg")"
    [[ -n "$last" ]] && printf 'The previous bump of this package is commit %s; start from git show %s and repeat what it changed. ' "$last" "$last"
    printf 'The Gentoo tree at /var/db/repos/gentoo may already have this version of the package or its eclasses; diff against it before writing changes. '
}

# Returns 0 on a commit, 1 when no bump was needed, 2 on failure.
bump_agent() {
    local pkg="$1" old="$2" new="${3:-}" reason="${4:-}" source="${5:-}" head prompt ctx
    ctx="$(agent_context "$pkg")"
    if [[ "$DRY_RUN" == 1 ]]; then
        info "[dry-run] would ask agent to assess $pkg (local $old${new:+, upstream $new}${reason:+; $reason})"
        return 1
    fi

    head="$(git rev-parse HEAD)"
    if [[ -n "$new" ]]; then
        prompt="Bump $pkg in this overlay from $old to $new. scripts/upstream-version.py found $new${source:+ using '$source'}; do not research the latest version again unless it looks wrong.${reason:+ Note: $reason. If an automatic attempt failed, inspect its output and build log, then fix the cause.} Decide whether this is a simple rename or needs package-specific work, preserve the source build and update fetched dependencies and the Manifest as needed. $ctx$AGENT_RULES"
    else
        prompt="Assess $pkg in this overlay (current version $old).${reason:+ Note: $reason.} Find and verify the latest appropriate upstream release. Determine whether a bump is appropriate and whether it is a simple rename or needs package-specific work. For Chromium, follow the three-channel instructions and build exactly one Chromium version at a time with no other package builds running. Preserve the source build and update fetched dependencies and the Manifest as needed. $ctx$AGENT_RULES"
    fi

    # A package is worked on until it is committed. The agent is asked again,
    # in the same session, with the failed build's work directory kept, so a
    # fix resumes from the last good phase. Heavy packages get more attempts
    # and nothing else runs until they are done.
    local attempt=0 max=2 rc
    in_list "$pkg" "${HEAVY_PKGS[@]}" && max=5
    while true; do
        attempt=$((attempt + 1))
        run_agent "$pkg" "$prompt"; rc=$?
        # The agent exits non-zero when it asked for input nobody can give, even
        # after committing; what counts is the repository.
        if [[ -n "$(git log --format=%h "$head..HEAD" -- "$pkg")" ]] && package_clean "$pkg"; then
            (( rc )) && info "agent exited with status $rc after committing $pkg; treating it as done"
            break
        fi
        if (( rc == 0 )) && package_clean "$pkg"; then
            clear_workdir "$pkg"
            info "agent made no commit for $pkg"
            return 1
        fi
        # An agent stopped by its time limit was still working: allow more turns.
        (( rc == 124 && max < 4 )) && max=$((max + 1))
        if (( rc == 2 )) || (( attempt >= max )); then
            echo "ERROR: agent bump failed for $pkg after $attempt attempt(s)" >&2
            leave_package "$pkg"
            return 2
        fi
        info "$pkg is not finished (agent status $rc); attempt $((attempt + 1)) of $max"
        prompt="The previous attempt did not finish $pkg: nothing is committed for it yet. Read git status -sb, git diff --stat for $pkg and the end of Portage's build.log in /var/tmp/portage/<category>/<package>-<version>/temp/, then fix the cause and carry on from where it stopped, resuming the failed phase and keeping the work directory; do not restore the package or start over. Do not stop until the package is installed, smoke-tested, checked with pkgcheck and committed, or you have a concrete reason it cannot be bumped, which you state. $AGENT_RULES"
    done
    clear_workdir "$pkg"
    if ! package_clean "$pkg"; then
        echo "ERROR: agent left uncommitted changes in $pkg" >&2
        leave_package "$pkg"
        return 2
    fi
    info "agent committed $pkg"
    return 0
}

# Emerging a release to test it replaces an installed 9999. Where Portage would
# pick the 9999 on this machine it is put back, which also shows whether its
# patches still apply. This goes by what is installed, so a rebuild that failed
# or was interrupted is tried again by the next run.
VDB=/var/db/pkg
live_preferred() {
    [[ -f "$1/$(pn_of "$1")-9999.ebuild" ]] &&
        compgen -G "$VDB/$1-[0-9]*" >/dev/null &&
        [[ "$(portageq best_visible / "$1")" == "$1-9999" ]]
}
live_replaced() {
    [[ ! -d "$VDB/$1-9999" ]] && live_preferred "$1"
}

# Returns 0 when the 9999 is installed again, 1 if it was skipped, 2 on failure.
rebuild_live() {
    local pkg="$1" reason prompt hints="scripts/bump-hints/${1//\//_}.md" attempt=0 max=2 rc
    if [[ "$DRY_RUN" == 1 ]]; then
        info "[dry-run] would rebuild $pkg-9999"
        return 1
    fi
    if ! package_clean "$pkg"; then
        info "skip $pkg-9999: uncommitted changes in $pkg"
        return 1
    fi
    local -a emerge_cmd=( env PORTAGE_TMPDIR=/var/tmp emerge )
    (( EUID == 0 )) || emerge_cmd=( sudo -n "${emerge_cmd[@]}" )
    if ! run_step "$pkg" live-emerge "${emerge_cmd[@]}" -1 "=$pkg-9999"; then
        reason="emerge failed"
    elif ! run_step "$pkg" live-smoke-test smoke_test "$pkg"; then
        reason="smoke test failed after emerge"
    else
        clear_workdir "$pkg"
        return 0
    fi

    info "$reason; asking agent to inspect and fix it"
    prompt="Get $pkg-9999 building and installed again. Testing a release of $pkg replaced the installed 9999, which is the version wanted on this machine, and the automatic rebuild failed: $reason; its output is in $LAST_STEP_LOG. This is not a version bump: leave the release ebuild and every file it uses as they are. If patches no longer apply to upstream's current source, rebase each one, keeping its author, description and behaviour. Drop a patch only when upstream has the same change, and name the upstream commit in your report. If a release ebuild also uses the patch, put the rebased copy in $pkg/files/9999/ under the same name and point only the 9999 ebuild at it; a patch only the 9999 uses is edited in place. Get the prepare phase to pass with every patch before starting the long build. Finish with $pkg-9999 installed and smoke-tested, and do not emerge a release afterwards. If you changed files, commit them with the subject '$pkg: rebase 9999 patches onto current upstream', or one that says what else you fixed. $([[ -f "$hints" ]] && echo "Read $hints first; it lists this package's pitfalls. ")$AGENT_RULES"
    while true; do
        attempt=$((attempt + 1))
        run_agent "$pkg-9999" "$prompt"; rc=$?
        if package_clean "$pkg" && ! live_replaced "$pkg" && smoke_test "$pkg"; then
            clear_workdir "$pkg"
            return 0
        fi
        (( rc == 124 && max < 4 )) && max=$((max + 1))
        if (( rc == 2 || attempt >= max )); then
            echo "ERROR: $pkg-9999 was not rebuilt after $attempt attempt(s)" >&2
            leave_package "$pkg"
            return 2
        fi
        info "$pkg-9999 is not finished (agent status $rc); attempt $((attempt + 1)) of $max"
        prompt="The previous attempt did not finish $pkg-9999: it has to be installed, pass its smoke test and have any changes committed. Read git status -sb, qlist -Iv $pkg and the end of Portage's build.log in /var/tmp/portage/$pkg-9999/temp/, then fix the cause and carry on from where it stopped, keeping the work directory. Leave the release ebuild and the files it uses alone. $AGENT_RULES"
    done
}

# Chromium rotates ebuilds between its stable, beta and unstable slots. The
# script applies the plan from scripts/chromium-channels.py and runs the builds
# itself; the agent is only asked to fix a specific failure. The first slot to
# build is emerged in /var/tmp/portage while the others are unpacked and
# configured in the roomier PREP_TMPDIR to catch patch and configure failures
# early. A rotation left uncommitted by an interrupted run is resumed, and a
# slot whose version is already installed is not rebuilt.
CHROMIUM=www-client/chromium
CHROMIUM_LOGS="$RUN_DIR/chromium"
PREP_TMPDIR=/home/fireburn/portage-tmp
CHROMIUM_FIX_ATTEMPTS=20
declare -A CHROMIUM_FIX_N=()

# A slot may also hold older ebuilds kept for a later promotion.
chromium_ebuild() { grep -l "^SLOT=\"$1\"" "$CHROMIUM"/chromium-*.ebuild 2>/dev/null | sort -V | tail -n1; }
chromium_version() { basename "$1" .ebuild | sed 's/^chromium-//'; }
chromium_built() {
    [[ "$(portageq best_version / "$CHROMIUM:$1")" == "$CHROMIUM-$2" ]]
}
chromium_bin() {
    case "$1" in stable) echo /usr/bin/chromium ;; *) echo "/usr/bin/chromium-$1" ;; esac
}

apply_chromium_plan() {
    local op a b c d
    while read -r op a b c d _; do
        case "$op" in
            copy|move)
                # op SLOT SRC -> DST
                if [[ "$op" == copy ]]; then
                    cp "$CHROMIUM/$b" "$CHROMIUM/$d" && git add "$CHROMIUM/$d"
                elif [[ "$b" != "$d" ]]; then
                    git mv "$CHROMIUM/$b" "$CHROMIUM/$d"
                fi || return 1
                sed -i "s/^SLOT=\".*\"/SLOT=\"$a\"/" "$CHROMIUM/$d" || return 1 ;;
            restore)
                # restore SLOT REV:SRC -> DST
                chromium_restore "${b%%:*}" "${b#*:}" "$d" || return 1
                sed -i "s/^SLOT=\".*\"/SLOT=\"$a\"/" "$CHROMIUM/$d" &&
                    git add "$CHROMIUM/$d" || return 1 ;;
            park) sed -i "s/^SLOT=\".*\"/SLOT=\"$a\"/" "$CHROMIUM/$b" && git add "$CHROMIUM/$b" || return 1 ;;
            remove) git rm -q "$CHROMIUM/$a" || return 1 ;;
        esac
    done <<<"$1"
}

# chromium_restore REV SRC DST -- bring back an ebuild, and any patches it
# names that have since gone, from the commit that last had them.
chromium_restore() {
    local rev="$1" src="$2" dst="$3" f
    git show "$rev:$CHROMIUM/$src" >"$CHROMIUM/$dst" || return 1
    while read -r f; do
        [[ -e "$CHROMIUM/files/$f" ]] && continue
        git cat-file -e "$rev:$CHROMIUM/files/$f" 2>/dev/null || continue
        git show "$rev:$CHROMIUM/files/$f" >"$CHROMIUM/files/$f" &&
            git add "$CHROMIUM/files/$f" || return 1
    done < <(grep -oE '\$\{FILESDIR\}/[^"[:space:])]+' "$CHROMIUM/$dst" | sed 's|^\${FILESDIR}/||')
}

# kill_tree PID... -- stop processes and all their descendants.
kill_tree() {
    local p
    for p in "$@"; do
        # shellcheck disable=SC2046
        kill_tree $(pgrep -P "$p")
        sudo -n kill -9 "$p" 2>/dev/null
    done
}

# Checksums of the patches and files in files/, to see what a fix changed.
chromium_files_sum() {
    (cd "$CHROMIUM" && find files -type f -print0 2>/dev/null | sort -z | xargs -0 -r md5sum)
}

# Slots whose ebuilds name a file that a fix to another slot changed. Their
# unpacked trees were patched with the old content, so they are prepared again.
CHROMIUM_REPREP=()
chromium_note_shared() {
    local slot="$1" before="$2" f other e
    while read -r f; do
        for other in stable beta unstable; do
            [[ "$other" == "$slot" ]] && continue
            e="$(chromium_ebuild "$other")"
            [[ -n "$e" ]] && grep -q "\${FILESDIR}/${f#files/}" "$e" || continue
            in_list "$other" "${CHROMIUM_REPREP[@]}" ||
                { CHROMIUM_REPREP+=("$other"); info "$f changed for $slot and is used by $other; $other will be prepared again"; }
        done
    done < <(diff <(echo "$before") <(chromium_files_sum) | sed -n 's/^[<>] [0-9a-f]*  //p' | sort -u)
}

# chromium_fix SLOT PHASE LOG TMPDIR -- ask the agent to fix one failure.
chromium_fix() {
    local slot="$1" phase="$2" flog="$3" tmp="$4" e v rc
    e="$(chromium_ebuild "$slot")"; v="$(chromium_version "$e")"
    [[ "$DRY_RUN" == 1 ]] && return 1
    info "asking the agent to fix $CHROMIUM $v ($slot): $phase failed"
    local before_sum
    before_sum="$(chromium_files_sum)"
    local n=$(( ${CHROMIUM_FIX_N[$slot]:-0} + 1 )) prev="" alog="$RUN_DIR/agent-${CHROMIUM//\//_}-$slot.log"
    CHROMIUM_FIX_N[$slot]=$n
    (( n > 1 )) && prev=" This is fix attempt $n of $((CHROMIUM_FIX_ATTEMPTS + 1)) for this slot; the earlier attempt did not leave the phase passing. Read only the last 40 lines of its transcript, $alog, and the failing log, then try a different fix; do not repeat what already failed. Never conclude that no fix is needed unless the phase itself passes when you resume it."
    run_agent "$CHROMIUM-$slot" "Chromium $v ($slot slot, $e) failed in $phase with PORTAGE_TMPDIR=$tmp. The end of the log is in $flog; the full build log is $tmp/portage/$CHROMIUM-$v/temp/build.log. Fix the cause in $e or its patches in $CHROMIUM/files; do not change the other slots' ebuilds. If the fix needs dev-build/gn or dev-build/gnrt updated, do that, emerge it and commit it on its own. Verify by resuming with 'sudo env PORTAGE_TMPDIR=$tmp ebuild $e <phase>' from the failed phase; clean first only if the fix changes patches, compilers or configure options. Keep working until that phase passes: if one fix does not work, read the new error and try the next, using as many turns as it takes; comparing against the previous unstable/beta ebuild and the patches in $CHROMIUM/files usually shows the cause. Do not run emerge for Chromium and do not commit Chromium; the caller rebuilds and commits it.$prev Never end your turn while a job you started is running."
    rc=$?
    # A build the agent left running, e.g. when the model server dropped, can
    # block on its dead terminal. Stop it; the next build resumes its work.
    # shellcheck disable=SC2046
    kill_tree $(pgrep -f -- "[/ ]chromium-$v([].[:space:]]|$)" | grep -vx "$$")
    chromium_note_shared "$slot" "$before_sum"
    # A failed agent turn is not the end: the caller runs the phase again and
    # asks again, up to CHROMIUM_FIX_ATTEMPTS. Only a dead model server stops it.
    (( rc == 2 )) && return 1
    (( rc )) && info "agent for $slot ended with status $rc; the phase is run again"
    return 0
}

# chromium_prepare SLOT -- unpack, patch and configure in PREP_TMPDIR, with fixes.
chromium_prepare() {
    local slot="$1" e attempt=0 plog
    plog="$CHROMIUM_LOGS/prepare-$slot.log"
    while true; do
        # The agent may rename or restore ebuilds, so resolve the path every time.
        e="$(chromium_ebuild "$slot")"
        if [[ -z "$e" ]]; then
            echo "ERROR: no $CHROMIUM ebuild has SLOT=\"$slot\"" >&2
            return 1
        fi
        info "preparing $slot ($(chromium_version "$e")) in $PREP_TMPDIR"
        if timed "$CHROMIUM-$slot" prepare \
            sudo -n env PORTAGE_TMPDIR="$PREP_TMPDIR" ebuild "$e" clean configure >"$plog" 2>&1; then
            sudo -n env PORTAGE_TMPDIR="$PREP_TMPDIR" ebuild "$e" clean >/dev/null 2>&1
            return 0
        fi
        (( attempt++ < CHROMIUM_FIX_ATTEMPTS )) || return 1
        chromium_fix "$slot" configure "$plog" "$PREP_TMPDIR" || return 1
    done
}

# chromium_emerge SLOT [ATTEMPTS] -- the real emerge in /var/tmp/portage. On a
# failure the agent fixes it and the emerge is repeated, up to ATTEMPTS times.
# With ATTEMPTS=0 it runs once, as the background build does, so that only one
# agent works on Chromium at a time. "resume" fixes the last failure first.
chromium_emerge() {
    local slot="$1" attempts="${2:-$CHROMIUM_FIX_ATTEMPTS}" e v attempt=0 elog features=""
    e="$(chromium_ebuild "$slot")"; v="$(chromium_version "$e")"
    elog="$CHROMIUM_LOGS/emerge-$slot.log"
    if [[ "$attempts" == resume ]]; then
        attempts=$CHROMIUM_FIX_ATTEMPTS
        (( attempt++ ))
        chromium_fix "$slot" "the emerge" "$elog.tail" /var/tmp || return 1
        features=keepwork
    elif [[ -e "/var/tmp/portage/$CHROMIUM-$v/.prepared" ]]; then
        # Left by an interrupted run or a fix that was not finished.
        features=keepwork
    fi
    while true; do
        # After a fix, keepwork resumes from the phases the agent completed;
        # the agent cleans the work directory when a fix needs a fresh build.
        info "emerging $slot ($v) in /var/tmp/portage${features:+, resuming its work directory}"
        # /var/tmp/portage is RAM; drop work directories of other versions left
        # by interrupted runs. Only one Chromium emerge uses it at a time.
        find /var/tmp/portage/"${CHROMIUM%/*}" -maxdepth 1 -name "${CHROMIUM#*/}-[0-9]*" \
            ! -name "${CHROMIUM#*/}-$v" -exec sudo -n rm -rf {} + 2>/dev/null
        # emerge replaces the saved environment in ${T}, so pkg_setup must run again.
        [[ -n "$features" ]] && sudo -n rm -f "/var/tmp/portage/$CHROMIUM-$v/.setuped"
        if timed "$CHROMIUM-$slot" emerge run_build "$elog" sudo -n env ${features:+FEATURES="$features"} \
            emerge -1 "=$CHROMIUM-$v"; then
            # keepwork leaves the work directory, which fills the tmpfs.
            [[ -n "$features" ]] && sudo -n ebuild "$e" clean >/dev/null 2>&1
            timed "$CHROMIUM-$slot" smoke-test timeout 120 "$(chromium_bin "$slot")" --headless=new \
                --no-sandbox --disable-gpu --dump-dom 'data:text/html,<p>smoke-ok</p>' 2>/dev/null |
                grep -q smoke-ok && return 0
            echo "ERROR: $slot ($v) installed but failed its smoke test" >&2
            return 1
        fi
        tail -n 80 "$elog" >"$elog.tail"
        (( attempt++ < attempts )) || return 1
        chromium_fix "$slot" "the emerge" "$elog.tail" /var/tmp || return 1
        features=keepwork
    done
}

# Paths one slot's commit covers: its ebuild, the patches that ebuild names
# in FILESDIR, the Manifest and, for the first commit, ebuilds the rotation
# removed.
chromium_slot_paths() {
    local slot="$1" e f
    e="$(chromium_ebuild "$slot")"
    grep -l "^SLOT=\"$slot\"" "$CHROMIUM"/chromium-*.ebuild
    printf '%s\n' "$CHROMIUM/Manifest"
    grep -oE '\$\{FILESDIR\}/[^"[:space:])]+' "$e" | sed "s|^\${FILESDIR}/|$CHROMIUM/files/|" |
        while read -r f; do [[ -e "$f" ]] && echo "$f"; done
}

# Whether a slot's own ebuild or patches differ from HEAD.
chromium_slot_changed() {
    local -a own=()
    mapfile -t own < <(chromium_slot_paths "$1" | grep -vx "$CHROMIUM/Manifest")
    [[ -n "$(git status --porcelain -- "${own[@]}")" ]]
}

# chromium_commit SLOT -- commit what changed for a slot that has just built.
chromium_commit() {
    local slot="$1" e v line
    local -a paths=()
    e="$(chromium_ebuild "$slot")"; v="$(chromium_version "$e")"
    mapfile -t paths < <(chromium_slot_paths "$slot" | sort -u)
    # Removed ebuilds belong to the first commit made.
    while read -r line; do paths+=("$line"); done < <(git ls-files --deleted "$CHROMIUM" |
        grep 'chromium-[0-9].*\.ebuild$'; git diff --cached --no-renames --name-only --diff-filter=D -- "$CHROMIUM")
    git add -A -- "${paths[@]}" 2>/dev/null
    if git diff --cached --quiet -- "${paths[@]}"; then
        info "$slot ($v): nothing to commit"
        return 0
    fi
    run_step "$CHROMIUM-$slot" pkgcheck pkgcheck scan --repo FireBurn "$CHROMIUM" || return 1
    git commit -q --only -m "$CHROMIUM: bump $slot to $v" -- "${paths[@]}" || return 1
    if ! run_step "$CHROMIUM-$slot" pkgcheck-commits pkgcheck_head; then
        git reset -q --soft HEAD~1
        return 1
    fi
    info "committed $CHROMIUM $slot $v"
    push_commits
}

# chromium_reprepare FIRST SLOT... -- prepare again the slots a later fix touched.
chromium_reprepare() {
    local first="$1" slot rc=0; shift
    local -a again=("${CHROMIUM_REPREP[@]}")
    CHROMIUM_REPREP=()
    for slot in "$@"; do
        in_list "$slot" "${again[@]}" || continue
        chromium_prepare "$slot" || { echo "ERROR: $slot does not configure after a change to a shared file" >&2; rc=1; }
    done
    in_list "$first" "${again[@]}" &&
        info "files used by $first changed after its build started; its emerge may need repeating"
    return "$rc"
}

# Check the Linux release channels at the start of a run, without a model.
# Sets CHROMIUM_PLAN (the file operations) and CHROMIUM_PENDING (one line per
# operation and per slot that is not installed yet). bump_chromium applies the
# same plan later, so what the run announces is what it does.
CHROMIUM_PLAN=""; CHROMIUM_PLAN_RC=0; CHROMIUM_PENDING=()
chromium_check() {
    local slot e v op a b c d _
    local -A target=()
    CHROMIUM_PLAN="$(timed "$CHROMIUM" channel-check scripts/chromium-channels.py 2>"$RUN_DIR/chromium-channels.err")"
    CHROMIUM_PLAN_RC=$?
    if (( CHROMIUM_PLAN_RC )); then
        CHROMIUM_PLAN="$(head -c 300 "$RUN_DIR/chromium-channels.err")"
        CHROMIUM_PENDING=("channel check failed: ${CHROMIUM_PLAN:-no output}")
        return
    fi
    for slot in stable beta unstable; do
        e="$(chromium_ebuild "$slot")"
        [[ -n "$e" ]] && target[$slot]="$(chromium_version "$e")"
    done
    while read -r op a b c d _; do
        case "$op" in
            copy|move|restore) CHROMIUM_PENDING+=("$op $a ${d#chromium-}"); target[$a]="${d#chromium-}"; target[$a]="${target[$a]%.ebuild}" ;;
            remove)    CHROMIUM_PENDING+=("remove ${a#chromium-}") ;;
        esac
    done <<<"$CHROMIUM_PLAN"
    CHROMIUM_PENDING=("${CHROMIUM_PENDING[@]//.ebuild/}")
    for slot in stable beta unstable; do
        v="${target[$slot]:-}"
        [[ -n "$v" ]] && ! chromium_built "$slot" "$v" && CHROMIUM_PENDING+=("build $slot $v")
    done
    return 0
}

bump_chromium() {
    local plan rc slot e v first pid ok=1
    local -a todo=()
    if [[ "$DRY_RUN" == 0 ]]; then
        exec {chromium_lock}>/tmp/fireburn-chromium-bump.lock
        flock -n "$chromium_lock" || { echo 'ERROR: another Chromium bump is running' >&2; return 2; }
        if pgrep -x emerge >/dev/null; then
            echo 'ERROR: another emerge is running; build Chromium on its own' >&2
            return 2
        fi
    fi
    plan="$CHROMIUM_PLAN"; rc=$CHROMIUM_PLAN_RC
    if (( rc )); then
        info "skip $CHROMIUM: ${plan:-channel check failed}"
        # An unfinished rotation still has slots to build from what is here.
        package_clean "$CHROMIUM" && return 1
        info "continuing with the uncommitted $CHROMIUM rotation already in the tree"
        plan=""
    fi
    if [[ -n "$plan" ]] && grep -qv '^keep' <<<"$plan"; then
        printf '%s\n' "$plan" | sed 's/^/   /'
        if [[ "$DRY_RUN" == 0 ]]; then
            apply_chromium_plan "$plan" || { echo "ERROR: could not apply the Chromium plan" >&2; return 2; }
        fi
    fi
    # A resumed rotation may have stopped before its Manifest was written.
    if [[ "$DRY_RUN" == 0 ]] && ! package_clean "$CHROMIUM"; then
        run_step "$CHROMIUM" manifest ebuild "$(chromium_ebuild stable)" manifest ||
            { echo "ERROR: Chromium manifest failed" >&2; return 2; }
    fi
    for slot in stable beta unstable; do
        e="$(chromium_ebuild "$slot")"; v="$(chromium_version "$e")"
        if chromium_built "$slot" "$v"; then
            info "$slot: $v already installed"
        else
            todo+=("$slot")
        fi
    done
    if (( ${#todo[@]} == 0 )) && package_clean "$CHROMIUM"; then
        info "$CHROMIUM: all slots up to date"
        return 1
    fi
    if [[ "$DRY_RUN" == 1 ]]; then
        info "[dry-run] would build and commit, one slot at a time: ${todo[*]:-nothing}"
        return 1
    fi
    mkdir -p "$CHROMIUM_LOGS"
    changed_any=0
    # Slots that are installed but not yet committed (an interrupted run).
    # While slots remain to build, an unchanged one must not take the removed
    # ebuilds and the Manifest into a commit of its own.
    for slot in stable beta unstable; do
        in_list "$slot" "${todo[@]}" && continue
        (( ${#todo[@]} )) && ! chromium_slot_changed "$slot" && continue
        chromium_commit "$slot" && { changed_any=1; push_commits; }
    done
    if (( ${#todo[@]} )); then
        first="${todo[0]}"
        chromium_emerge "$first" 0 &
        pid=$!
        for slot in "${todo[@]:1}"; do
            chromium_prepare "$slot" || { echo "ERROR: $slot does not configure" >&2; ok=0; }
        done
        chromium_reprepare "$first" "${todo[@]:1}" || ok=0
        if ! wait "$pid"; then
            chromium_emerge "$first" resume || { echo "ERROR: $first did not build" >&2; ok=0; }
            chromium_reprepare "$first" "${todo[@]:1}" || ok=0
        fi
        if (( ok )); then
            chromium_commit "$first" && { changed_any=1; push_commits; } || ok=0
        fi
        if (( ok )); then
            for slot in "${todo[@]:1}"; do
                chromium_emerge "$slot" || { echo "ERROR: $slot did not build" >&2; ok=0; break; }
                chromium_commit "$slot" && { changed_any=1; push_commits; } || { ok=0; break; }
            done
        fi
    fi
    if (( ! ok )); then
        info "$CHROMIUM has uncommitted slots; the next run resumes from what is installed"
        return 2
    fi
    (( changed_any )) && return 0
    return 1
}

# One agent run for all outdated members of a batch group, e.g. ROCm, which
# share a release and must be built together in dependency order.
# Adds committed packages to BUMPED and the rest to failed.
bump_group() {
    local group="$1" new="$2" pkg head prompt; shift 2
    local -a pkgs=("$@")
    if [[ "$DRY_RUN" == 1 ]]; then
        info "[dry-run] would ask one agent to bump $group to $new: ${pkgs[*]}"
        return
    fi
    head="$(git rev-parse HEAD)"
    prompt="Bump the $group group in this overlay to $new: ${pkgs[*]}. scripts/upstream-version.py found $new from the group's entry in scripts/upstream-sources; do not research the latest version again unless it looks wrong. These packages share one upstream release. Review upstream changes once for the whole group and update every ebuild. If the group has a -meta package, add any new member package to it and build the group through it with emerge --update --deep on the meta package, which is in @world; otherwise use a single emerge -1 of all the new versions so Portage orders them. If one fails, fix it and resume rather than restarting the group. Commit each package separately. $AGENT_RULES"
    run_agent "$group" "$prompt" || echo "ERROR: agent run for $group failed" >&2
    for pkg in "${pkgs[@]}"; do
        if ! package_clean "$pkg"; then
            echo "ERROR: agent left uncommitted changes in $pkg" >&2
            leave_package "$pkg"
            failed+=("$pkg")
        elif [[ -n "$(git log --format=%h "$head..HEAD" -- "$pkg")" ]]; then
            changed=1
        else
            failed+=("$pkg")
        fi
    done
}

# Print ebuilds that share a slot with another non-live ebuild of the package.
extra_ebuilds() {
    local pkg="$1" e cpv slot
    local -A seen=()
    for e in "$pkg"/*.ebuild; do
        cpv="${pkg%/*}/$(basename "$e" .ebuild)"
        [[ "$cpv" == *9999* ]] && continue
        slot="$(portageq metadata / ebuild "$cpv" SLOT 2>/dev/null)"
        slot="${slot%%/*}"
        [[ -n "${seen[$slot]:-}" ]] && echo "$cpv shares SLOT $slot with ${seen[$slot]}"
        seen[$slot]="$cpv"
    done
}

# --- main -----------------------------------------------------------------
# Put back what earlier runs could not finish.
for p in "$PARK_DIR"/*.patch; do
    [[ -e "$p" ]] || continue
    if [[ "$DRY_RUN" == 1 ]]; then
        info "unfinished work to resume: $p"
    elif git apply --index "$p" 2>"$RUN_DIR/unpark.err"; then
        git apply --numstat -z "$p" | tr '\0' '\n' | cut -f3 >>"$OWN_PATHS"
        mv "$p" "$RUN_DIR/"
        info "resuming unfinished work from ${p##*/}"
    else
        mv "$p" "$p.stale"
        echo "ERROR: unfinished work no longer applies; starting afresh, it is kept in $p.stale" >&2
    fi
done
if [[ -s "$OWN_PATHS" ]]; then
    git diff --cached --binary --no-renames >"$STAGED"
    RESTORED=0
fi

START_HEAD="$(git rev-parse HEAD)"
changed=0
[[ "$DRY_RUN" == 0 ]] && sudo -n find "$SCRATCH" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null
failed=()
inferred=()
declare -A GROUP_PKGS=() GROUP_VER=()

log "checking upstream versions"
VERSIONS="$RUN_DIR/versions.tsv"
timed - version-check scripts/upstream-version.py "${WORK[@]}" >"$VERSIONS" ||
    die "scripts/upstream-version.py failed"

# Ebuilds slotted by version (SLOT="${PV}"), even a lone one: versions are added when
# a consumer needs one, so a newer upstream release is not a reason to bump.
on_demand() {
    local f n=0
    for f in "$1"/*.ebuild; do
        [[ "$f" == *-9999.ebuild ]] && continue
        grep -q '^SLOT="${PV}"' "$f" || return 1
        n=$((n + 1))
    done
    (( n > 0 ))
}

# One ebuild per package, none live: a plain rename can bump it.
mechanical() {
    local pkg="$1" n
    in_list "$pkg" "${AI_PKGS[@]}" && return 1
    in_list "$pkg" "${HEAVY_PKGS[@]}" && return 1
    n=$(ls "$pkg"/*.ebuild 2>/dev/null | grep -vc -- '-9999')
    (( n == 1 ))
}

# Sort candidates into queues: quick mechanical bumps first so their commits
# land early, then agent work, groups, slow source builds (HEAVY_PKGS) and
# Chromium last.
SEP=$'\037'
Q_SIMPLE=(); Q_AGENT=(); Q_HEAVY=(); Q_CHROMIUM=(); skipped=()
n_current=0
# A tab IFS would merge empty columns, so read with a non-whitespace separator.
while IFS=$'\037' read -r pkg status old new group batch source note <&3; do
    [[ "$note" == inferred* ]] && inferred+=("${note#*record as: }")
    if [[ "$pkg" != www-client/chromium ]] && ! package_clean "$pkg"; then
        prev="$(unfinished_run "$pkg")"
        if [[ -n "$prev" ]]; then
            row="$pkg${SEP}resume$SEP$old$SEP$new$SEP$SEP$SEP$SEP$prev"
            if in_list "$pkg" "${HEAVY_PKGS[@]}"; then Q_HEAVY+=("$row"); else Q_AGENT+=("$row"); fi
            continue
        fi
    else
        [[ "$DRY_RUN" == 0 ]] && forget_unfinished "$pkg"
    fi
    case "$status" in
        live|skip) continue ;;
        current)   n_current=$((n_current + 1)); continue ;;
        older)     skipped+=("$pkg: upstream $new is older than local $old"); continue ;;
    esac
    row="$pkg$SEP$status$SEP$old$SEP$new$SEP$group$SEP$batch$SEP$source$SEP$note"
    if [[ "$pkg" == www-client/chromium ]]; then
        (( SKIP_CHROMIUM )) && { skipped+=("$pkg: --skip-chromium"); continue; }
        chromium_check
        if (( ${#CHROMIUM_PENDING[@]} == 0 )) && package_clean "$pkg"; then
            n_current=$((n_current + 1)); continue
        fi
        (( ${#CHROMIUM_PENDING[@]} )) || CHROMIUM_PENDING=("finish the uncommitted rotation in the tree")
        Q_CHROMIUM+=("$row"); continue
    fi
    if [[ "$status" == newer ]] && on_demand "$pkg"; then
        skipped+=("$pkg: one slot per version, added when a package needs it ($old -> $new)"); continue
    fi
    if ! package_clean "$pkg"; then
        skipped+=("$pkg: uncommitted changes ($status${new:+ $old -> $new})"); continue
    fi
    if [[ "$status" == newer && -n "$batch" ]]; then
        GROUP_PKGS[$group]+="$pkg "
        GROUP_VER[$group]="$new"
        continue
    fi
    if [[ "$status" == newer ]] && mechanical "$pkg"; then
        Q_SIMPLE+=("$row")
    elif in_list "$pkg" "${HEAVY_PKGS[@]}"; then
        Q_HEAVY+=("$row")
    else
        Q_AGENT+=("$row")
    fi
done 3< <(tr '\t' '\037' <"$VERSIONS")

# Seconds a package usually takes: the median of its last five successful
# bumps, or of its emerges if it has none.
declare -A COST=()
while IFS=$'\t' read -r pkg secs; do COST[$pkg]=$secs; done < <(
    python3 - "$TIMINGS" <<'PY'
import statistics, sys
seen = {"total": {}, "emerge": {}}
with open(sys.argv[1]) as f:
    for line in f:
        row = line.rstrip("\n").split("\t")
        if len(row) < 6 or row[3] not in seen or row[5] != "0" or row[0].endswith("-dry"):
            continue
        seen[row[3]].setdefault(row[2], []).append(float(row[4]))
for pkg, secs in {**seen["emerge"], **seen["total"]}.items():
    print(pkg, round(statistics.median(secs[-5:])), sep="\t")
PY
)

# quickest_first ROW... -- order rows by COST. A package with no history counts
# as five minutes, or for a heavy one as hours, in HEAVY_PKGS order.
quickest_first() {
    local row pkg cost i
    for row; do
        pkg="${row%%"$SEP"*}"
        cost="${COST[$pkg]:-}"
        if [[ -z "$cost" ]]; then
            cost=300
            for i in "${!HEAVY_PKGS[@]}"; do
                [[ "${HEAVY_PKGS[i]}" == "$pkg" ]] && cost=$((10800 + i))
            done
        fi
        printf '%s\t%s\n' "$cost" "$row"
    done | sort -s -t$'\t' -k1,1n | cut -f2-
}
(( ${#Q_SIMPLE[@]} )) && mapfile -t Q_SIMPLE < <(quickest_first "${Q_SIMPLE[@]}")
(( ${#Q_AGENT[@]} )) && mapfile -t Q_AGENT < <(quickest_first "${Q_AGENT[@]}")
(( ${#Q_HEAVY[@]} )) && mapfile -t Q_HEAVY < <(quickest_first "${Q_HEAVY[@]}")

n_group=0
for group in "${!GROUP_PKGS[@]}"; do n_group=$((n_group + 1)); done
TOTAL=$(( ${#Q_SIMPLE[@]} + ${#Q_AGENT[@]} + ${#Q_HEAVY[@]} + n_group + ${#Q_CHROMIUM[@]} ))
info "$n_current up to date; $TOTAL to process"
print_queue() {
    local title="$1" row pkg status old new group batch source note line
    shift
    (( $# )) || return 0
    info "$title ($#):"
    for row in "$@"; do
        IFS=$'\037' read -r pkg status old new group batch source note <<<"$row"
        case "$status" in
            newer) line="$old -> $new" ;;
            retry) line="retry $old -> $new" ;;
            resume) line="resume unfinished bump" ;;
            *)     line="$status $old${note:+ ($note)}" ;;
        esac
        [[ "$note" == slots:* ]] && line="$line  [${note#slots: }]"
        [[ -n "${COST[$pkg]:-}" ]] && line="$line  (~$(( (COST[$pkg] + 59) / 60 ))m)"
        printf '      %-36s %s\n' "$pkg" "$line"
    done
}
print_queue "mechanical" "${Q_SIMPLE[@]}"
print_queue "agent" "${Q_AGENT[@]}"
for group in "${!GROUP_PKGS[@]}"; do
    info "group $group -> ${GROUP_VER[$group]}:"
    for p in ${GROUP_PKGS[$group]}; do printf '      %s\n' "$p"; done
done
print_queue "heavy" "${Q_HEAVY[@]}"
if (( ${#Q_CHROMIUM[@]} )); then
    info "chromium:"
    for line in "${CHROMIUM_PENDING[@]}"; do printf '      %s\n' "$line"; done
fi
live=()
for pkg in "${WORK[@]}"; do
    if [[ ! -d "$VDB/$pkg-9999" ]] ||
       printf '%s\n' "${Q_SIMPLE[@]}" "${Q_AGENT[@]}" "${Q_HEAVY[@]}" "${GROUP_PKGS[@]}" |
           tr "$SEP " '\n\n' | grep -qxF -- "$pkg"; then
        live_preferred "$pkg" && live+=("$pkg")
    fi
done
if (( ${#live[@]} )); then
    info "9999 to rebuild if a release is installed over it (${#live[@]}):"
    for pkg in "${live[@]}"; do printf '      %s\n' "$pkg"; done
fi
if (( ${#skipped[@]} )); then
    info "skipped:"
    for line in "${skipped[@]}"; do info "  $line"; done
fi

results=()
IDX=0

# process_row ROW -- bump one package. Sets rc: 0 committed, 1 nothing to do, 2 failed.
process_row() {
    local pkg status old new group batch source note start=$EPOCHREALTIME
    IFS=$'\037' read -r pkg status old new group batch source note <<<"$1"
    IDX=$((IDX + 1))
    log "[$IDX/$TOTAL] $pkg: $status${new:+ $old -> $new}"
    CURRENT_PKG="$pkg"
    [[ "$DRY_RUN" == 0 ]] && mark_unfinished "$pkg"
    case "$status" in
        agent)
            if [[ "$pkg" == www-client/chromium ]]; then
                bump_chromium
            else
                bump_agent "$pkg" "$old" "" "$note"
            fi ;;
        retry)
            bump_agent "$pkg" "$old" "$new" "$note" ;;
        resume)
            bump_agent "$pkg" "$old" "" "an earlier run did not finish this bump; its uncommitted work is back in the overlay; keep that work and finish it, including any new packages it added (git status). Its transcripts are $note/agent-${pkg//\//_}*.log and, if the build failed, its log is $note/build-${pkg//\//_}.log" ;;
        error)
            bump_agent "$pkg" "$old" "" "the upstream version lookup '$source' failed ($note); fix its scripts/upstream-sources entry" ;;
        newer)
            if mechanical "$pkg"; then
                local url; url="$(readiness_url "$pkg" "$new")"
                if [[ -n "$url" && "$(http_code "$url")" != 2* ]]; then
                    info "skip $pkg: $new artifact not available yet"
                    CURRENT_PKG=""
                    [[ "$DRY_RUN" == 0 ]] && forget_unfinished "$pkg"
                    return 1
                fi
                bump_simple "$pkg" "$old" "$new"
            else
                # Slotted packages (Java) carry the outdated slots in the note.
                bump_agent "$pkg" "$old" "$new" "$([[ "$note" == slots:* ]] && echo "$note")" "$source"
            fi ;;
        *)
            info "unexpected status '$status' for $pkg"; return 1 ;;
    esac
    rc=$?
    CURRENT_PKG=""
    if [[ "$DRY_RUN" == 0 ]]; then
        commit_notes "$pkg"
        package_clean "$pkg" && forget_unfinished "$pkg"
    fi
    record "$pkg" total "$start" "$rc" "$status $old${new:+ -> $new}"
    case "$rc" in
        0) changed=1; [[ "$DRY_RUN" == 0 ]] && forget_unfinished "$pkg"; results+=("$([[ "$DRY_RUN" == 1 ]] && echo would-bump || echo bumped)  $pkg ${new:+$old -> $new}"); push_commits ;;
        2) failed+=("$pkg"); results+=("FAILED  $pkg ${new:+$old -> $new}") ;;
        3) results+=("deferred $pkg ${new:+$old -> $new}") ;;
        *) results+=("no-op   $pkg") ;;
    esac
    return "$rc"
}

# Put back every 9999 that a release has replaced, once per run for each.
LIVE_TRIED=()
rebuild_replaced() {
    local pkg head
    local -a rows=()
    for pkg in "${WORK[@]}"; do
        in_list "$pkg" "${LIVE_TRIED[@]}" && continue
        live_replaced "$pkg" && rows+=("$pkg$SEP")
    done
    (( ${#rows[@]} )) || return 0
    mapfile -t rows < <(quickest_first "${rows[@]}")
    for pkg in "${rows[@]%"$SEP"}"; do
        LIVE_TRIED+=("$pkg")
        log "rebuilding $pkg-9999"
        CURRENT_PKG="$pkg"
        head="$(git rev-parse HEAD)"
        rebuild_live "$pkg"
        case $? in
            0) results+=("rebuilt $pkg-9999") ;;
            2) failed+=("$pkg-9999"); results+=("FAILED  $pkg-9999 rebuild") ;;
        esac
        CURRENT_PKG=""
        commit_notes "$pkg"
        if [[ -n "$(git log --format=%h "$head..HEAD" -- "$pkg")" ]]; then
            changed=1
            push_commits
        fi
    done
}

DEFER=1
for row in "${Q_SIMPLE[@]}"; do
    process_row "$row"
done
DEFER=0

for row in "${Q_AGENT[@]}"; do
    process_row "$row"
done

# Bumps that failed their automatic attempt: the entries are pkg, fields, note.
for (( i = 0; i < ${#DEFERRED[@]}; i += 3 )); do
    TOTAL=$((TOTAL + 1))
    process_row "${DEFERRED[i]}${DEFERRED[i+1]}${DEFERRED[i+2]}"
done

for group in "${!GROUP_PKGS[@]}"; do
    start=$EPOCHREALTIME
    read -r -a members <<<"${GROUP_PKGS[$group]}"
    IDX=$((IDX + 1))
    log "[$IDX/$TOTAL] $group -> ${GROUP_VER[$group]} (${#members[@]} packages)"
    before=$(git rev-parse HEAD)
    bump_group "$group" "${GROUP_VER[$group]}" "${members[@]}"
    commit_notes "$group"
    record "$group" total "$start" 0 "${#members[@]} packages -> ${GROUP_VER[$group]}"
    [[ "$(git rev-parse HEAD)" != "$before" ]] && { results+=("bumped  $group -> ${GROUP_VER[$group]}"); push_commits; }
done

rebuild_replaced

for row in "${Q_HEAVY[@]}"; do
    process_row "$row"
done
rebuild_replaced

for row in "${Q_CHROMIUM[@]}"; do
    process_row "$row"
done

[[ "$changed" == 1 ]] && push_commits
record - run "$RUN_START" 0
[[ "$DRY_RUN" == 0 ]] && restore_index

mapfile -t extras < <(
    for pkg in "${WORK[@]}"; do
        [[ -n "$(git log --format=%h "$START_HEAD..HEAD" -- "$pkg")" ]] && extra_ebuilds "$pkg"
    done
)
if (( ${#extras[@]} )); then
    log "bumped packages with more than one ebuild per slot"
    for line in "${extras[@]}"; do info "$line"; done
fi

if (( ${#inferred[@]} )); then
    log "inferred sources; add these to scripts/upstream-sources"
    for line in "${inferred[@]}"; do info "$line"; done
fi
if ! git diff --quiet "$START_HEAD" HEAD -- scripts/upstream-sources; then
    log "scripts/upstream-sources was updated"
    git --no-pager diff "$START_HEAD" HEAD -- scripts/upstream-sources
fi

if (( ${#results[@]} )); then
    log "results"
    for line in "${results[@]}"; do info "$line"; done
fi

if (( ${#HANDOFF[@]} )); then
    log "needs an agent (prompts in $RUN_DIR/handoff/)"
    for pkg in "${HANDOFF[@]}"; do info "$pkg"; done
fi

if (( ${#UNFINISHED[@]} )); then
    log "unfinished"
    for pkg in "${UNFINISHED[@]}"; do info "$pkg"; done
fi

log "slowest steps"
awk -F'\t' -v run="$RUN_ID" '$1 == run && $4 != "run" && $4 != "total"' "$TIMINGS" |
    sort -t$'\t' -k5,5gr | head -n 10 |
    awk -F'\t' '{ printf "   %8.1fs  %-10s %s %s\n", $5, $4, $3, $7 }'
info "run took $(elapsed "$RUN_START")s; log: $RUN_LOG"

if [[ "${#failed[@]}" -gt 0 ]]; then
    log "failed"
    for pkg in "${failed[@]}"; do
        info "$pkg"
    done
    exit 1
fi

log "done"
