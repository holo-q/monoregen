# picture/build.nu — orchestrator: wires the leaves into one Picture record.
#
# This is the single entrypoint every command except `git` calls. It:
#   1. fetches gh state (or loads the cache when --cached)
#   2. scans local clones + synthesizes upstream-only entries
#   3. applies all resolution chains per project
#   4. tags each project with a status: 'rendered' / 'shadow' / 'no-section' /
#      'blacklisted'
#   5. returns the Picture: { orgmap, projects, plugins, scan_meta }
#
# The Picture contains EVERY project (rendered + shadow + blacklisted +
# no-section) so emitters can filter to whatever subset they need:
#   - emit/readme.nu     → status == 'rendered' only
#   - emit/marketplace.nu → uses plugins, doesn't read projects
#   - emit/report.nu     → all statuses, sectioned in the diagnostic
#   - emit/sync.nu       → all renderable (rendered + shadow), inscribes both
#                          since shadow projects can become rendered later
#                          when the user adds them to [sections] or pushes
#
# Picture is the single source of truth — emitters never re-scan or re-fetch.

use ./orgmap.nu *
use ./gh.nu *
use ./scan.nu *
use ./resolve.nu *

# Build the canonical Picture from a parsed orgmap. Pass --cached to skip
# the gh fetch and read from disk cache; pass --quiet to silence progress
# output (used by emitters that build their own picture for diff purposes).
export def build-picture [
    orgmap: record
    --cached
    --quiet
] {
    let gh_org = $orgmap.scan.gh_org
    let gh_fallback = ($orgmap.scan.gh_fallback? | default false)
    let gh_cache_path = ($orgmap.output? | default {} | get --optional gh_cache | default '')
    let blacklist = ($orgmap.scan.blacklist? | default [])

    # ─── gh state: cache or fetch ─────────────────────────────────────
    let cached_payload = if $cached and ($gh_cache_path | str length) > 0 {
        load-gh-cache $gh_cache_path $gh_org
    } else { null }
    let use_cache = ($cached_payload != null)

    let repos = if $use_cache {
        if not $quiet { print $"using gh cache from ($cached_payload.fetched_at) — skipping fetch" }
        $cached_payload.repos
    } else {
        if not $quiet { print $"scanning ($gh_org)..." }
        list-repos $gh_org
    }
    if not $quiet { print $"  ($repos | length) non-fork, non-archived repos" }

    let plugins = if $use_cache {
        $cached_payload.plugins
    } else {
        build-plugins $gh_org $repos
    }
    if not $quiet { print $"  found ($plugins | length) plugins" }

    if not $use_cache and (($gh_cache_path | str length) > 0) {
        save-gh-cache $gh_cache_path $gh_org $repos $plugins
    }

    let gh_descs = (build-gh-desc-map $repos)

    # ─── scan local + synth upstream ──────────────────────────────────
    if not $quiet { print '  scanning workspaces for projects...' }
    let local_raw = (scan-projects $orgmap)
    if not $quiet { print $"  ($local_raw | length) local projects discovered" }
    let upstream_raw = (synth-upstream-projects $repos $local_raw $orgmap)
    if not $quiet { print $"  ($upstream_raw | length) upstream-only projects to merge" }

    let raw = ($local_raw | append $upstream_raw)

    # ─── resolve + classify ───────────────────────────────────────────
    # Every raw project gets resolved + classified. Status determines
    # whether the project renders publicly (status == 'rendered') or just
    # shows up in the diagnostic report. Empty descriptions are no longer
    # a hard skip — they render with an empty cell and ☐ icon.
    let projects = (
        $raw
        | each {|p|
            let desc_resolved = (resolve-description $p $orgmap $gh_descs $gh_org $gh_fallback)
            let section = (resolve-section $p $orgmap)
            let tags = (project-tags $p $orgmap $gh_descs $gh_org)
            let has_orgmap = ('orgmap' in $tags)
            let has_gh      = ('gh' in $tags)

            # Public-render gate: a project renders publicly when announced
            # via either explicit orgmap declaration ([sections]/[overrides])
            # or an upstream GH repo. Locally-cloned projects that are
            # neither in orgmap nor pushed to GH are "shadow" — visible in
            # --report (struck-through), never in the public README.
            let status = if ($p.name in $blacklist) {
                'blacklisted'
            } else if ($section == null) {
                'no-section'
            } else if not ($has_orgmap or $has_gh) {
                'shadow'
            } else {
                'rendered'
            }

            {
                name: $p.name
                workspace: $p.workspace
                path: $p.path
                gh_repo: $p.gh_repo
                git_meta: $p.git_meta
                display_name: (resolve-display-name $p $orgmap)
                description: ($desc_resolved.value | default '')
                description_source: $desc_resolved.source
                tagline: (resolve-tagline $p $orgmap)
                section: $section
                stage: (resolve-stage $p $orgmap)
                tags: $tags
                status: $status
            }
        }
    )

    if not $quiet {
        let n_rendered = ($projects | where status == 'rendered' | length)
        let n_shadow   = ($projects | where status == 'shadow'   | length)
        let n_no_sect  = ($projects | where status == 'no-section' | length)
        print $"  ($n_rendered) rendered · ($n_shadow) shadow · ($n_no_sect) no-section"
    }

    {
        orgmap: $orgmap
        projects: $projects
        plugins: $plugins
        scan_meta: {
            gh_org: $gh_org
            gh_fallback: $gh_fallback
            n_local: ($local_raw | length)
            n_upstream: ($upstream_raw | length)
            n_repos: ($repos | length)
        }
    }
}
