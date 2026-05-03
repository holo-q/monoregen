# picture/gh.nu — GitHub data layer + on-disk cache.
#
# All GitHub API I/O lives here. Two-step pipeline:
#   list-repos       single `gh repo list` for the whole org
#   build-plugins    parallel `gh api .../contents/.claude-plugin/plugin.json`
#                    per repo — discovers Claude Code plugin manifests
#
# Both results snapshot to a JSON cache (load-gh-cache / save-gh-cache).
# Subsequent --cached invocations skip the network entirely. The cache is
# keyed by (gh_org, cache_path) so swapping orgs invalidates automatically.
#
# Pure module — no internal deps. Callers pass the gh org name + cache path
# explicitly; nothing is read from the repomap config in here.

# ─── repo list ─────────────────────────────────────────────────────────

# Fetch every non-fork, non-archived repo for the org. `defaultBranchRef`
# is required because Codex's `url` source resolves the named ref at clone
# time — hardcoding "main" 404s on legacy repos whose default is still
# "master" (caught when python-devtools-mcp's install failed silently
# after the rest of the manifest was correct).
export def list-repos [org: string] {
    gh repo list $org --limit 500 --json name,description,isFork,isArchived,defaultBranchRef
    | from json
    | where {|r| (not $r.isFork) and (not $r.isArchived) }
}

# Build a name → description map for the org. Reused by description
# resolution so we only do one network round-trip even for 70+ projects.
export def build-gh-desc-map [repos: list] {
    $repos
    | reduce --fold {} {|r, acc|
        $acc | upsert $r.name ($r.description | default '')
    }
}

# ─── plugin manifest discovery ─────────────────────────────────────────

# Fetch a single repo's .claude-plugin/plugin.json (if present) via the
# GitHub Contents API, base64-decode it, and parse JSON. Returns null when
# the file doesn't exist or fails to parse.
export def fetch-manifest [org: string, repo: string] {
    let res = (gh api $"repos/($org)/($repo)/contents/.claude-plugin/plugin.json" --jq .content | complete)
    if $res.exit_code != 0 { return null }
    # GitHub Contents API returns base64 with \n every 60 chars — strip before decoding.
    try {
        $res.stdout
        | str replace --all "\n" ""
        | str trim
        | decode base64
        | decode utf-8
        | from json
    } catch { null }
}

# Convert one repo's plugin manifest into a marketplace.json plugin entry.
# Returns null when the repo has no manifest or the manifest lacks a name.
#
# Source shape: `url` with full git URL + ref. Codex's marketplace
# resolver (codex_core_plugins::marketplace) supports `local`, `url`, and
# `git-subdir` and silently skips the Claude-Code-flavored `github`
# shorthand with a "skipping marketplace plugin with unsupported source"
# WARN — discovered when adding holo-q/.github to Codex and finding the
# cross-repo aggregator loaded but resolved zero plugins. The `url` form
# is the canonical Codex shape and Anthropic's loader accepts it via its
# marketplace.schema.json `source` union.
#
# `policy` and `category` are documented as always-include in Codex's
# plugin-creator spec. Defaults — AVAILABLE / ON_INSTALL / development —
# match the existing standalone plugin marketplaces.
export def to-plugin-entry [org: string, repo: record] {
    let m = (fetch-manifest $org $repo.name)
    if $m == null { return null }
    let name = ($m | get --optional name)
    if ($name | is-empty) { return null }
    let desc = (
        $m
        | get --optional description
        | default ($repo.description | default '')
    )
    # Per-repo default branch from `gh repo list` — must not hardcode "main",
    # see comment on list-repos.
    let ref = ($repo | get --optional defaultBranchRef | default {} | get --optional name | default 'main')
    print $"  + ($name)  \(($repo.name)@($ref)\)"
    {
        name: $name
        description: $desc
        source: { source: 'url' url: $"https://github.com/($org)/($repo.name).git" ref: $ref }
        policy: { installation: 'AVAILABLE' authentication: 'ON_INSTALL' }
        category: 'development'
    }
}

# Scan every repo in the org for a Claude Code plugin manifest. Each repo
# requires a separate `gh api` call — N sequential calls = ~N seconds of
# latency, so par-each parallelizes (default concurrency = available cores).
# Print order may interleave under load; the final `sort-by name`
# re-stabilizes output.
export def build-plugins [org: string, repos: list] {
    print $"  scanning ($repos | length) repos for plugin manifests \(parallel\)..."
    $repos | par-each {|repo| to-plugin-entry $org $repo } | compact | sort-by name
}

# ─── on-disk cache ─────────────────────────────────────────────────────
# `repos` (from `gh repo list`) and `plugins` (from per-repo plugin.json
# fetches) are both expensive — the live-reload path doesn't need fresh GH
# data, so we snapshot both into one JSON blob and load from disk on
# `--cached` runs. The cache is keyed by `org` so swapping orgs invalidates.
# `fetched_at` is informational only — TTL-free; explicit `--cached` opt-in
# means the user is responsible for re-priming when GH state actually moves.

export def save-gh-cache [path: string, org: string, repos: list, plugins: list] {
    let target = ($path | path expand)
    let parent = ($target | path dirname)
    if not ($parent | path exists) { mkdir $parent }
    let payload = {
        org: $org
        fetched_at: (date now | format date '%Y-%m-%dT%H:%M:%S')
        repos: $repos
        plugins: $plugins
    }
    $payload | to json --indent 2 | save --force $target
    print $"  wrote gh cache — ($target)"
}

export def load-gh-cache [path: string, org: string] {
    let target = ($path | path expand)
    if not ($target | path exists) { return null }
    try {
        let payload = (open $target)
        if ($payload.org? != $org) {
            print $"  gh cache org mismatch \(cache=($payload.org?), requested=($org)\) — refetching"
            return null
        }
        $payload
    } catch { null }
}
