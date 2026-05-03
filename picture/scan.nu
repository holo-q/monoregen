# picture/scan.nu — filesystem walking + upstream-only synthesis.
#
# Three inputs combine to form the raw project list:
#   1. local clones in each `[scan].roots` directory (scan-projects)
#   2. upstream-only repos that aren't cloned anywhere (synth-upstream-projects)
#   3. blacklist filters applied to both
#
# Each project record carries its provenance — `workspace` (which root it
# came from, or null for upstream-only), `gh_repo` ("org/repo" or null),
# and the parsed `.git-meta` record (or null). resolve.nu walks these
# records via per-field chains.
#
# Pure-ish module: hits the filesystem (ls + git subprocess) but takes the
# orgmap record explicitly. No internal monoregen deps.

# Parse `git@github.com:org/repo.git` and `https://github.com/org/repo.git`
# into `org/repo`. Returns null when origin is missing or not GitHub.
export def gh-repo-from-remote [project_path: string] {
    let res = (git -C $project_path remote get-url origin | complete)
    if $res.exit_code != 0 { return null }
    let url = ($res.stdout | str trim)
    if ($url | is-empty) { return null }
    let stripped = (
        $url
        | str replace --regex '^(https://github\.com/|git@github\.com:)' ''
        | str replace --regex '\.git/?$' ''
        | str replace --regex '/$' ''
    )
    if ($stripped | str contains '/') { $stripped } else { null }
}

# Load the optional `.git-meta` file at the project root. This is a
# per-project author-owned TOML record that supplies description / tagline /
# stage / section without needing a orgmap override. Returns null when
# missing. Resolution chains in resolve.nu consult this between override
# and gh-fallback tiers.
export def load-git-meta [project_path: string] {
    let target = $"($project_path)/.git-meta"
    if not ($target | path exists) { return null }
    try { open $target } catch { null }
}

# Walk every `[scan].roots` directory and return one record per local
# clone. Filters:
#   - non-directories are skipped
#   - container folders (no `.git` inside) are skipped — see repo-cosmic
#     which holds nested cosmic-* clones but is itself just a folder
#
# Blacklist is NOT applied here — build.nu's status field carries it as
# 'blacklisted' so the diagnostic report can surface those entries. Filter
# happens at the rendering tier, not the scan tier. Single scan source.
#
# Cross-root duplicates are deduped first-match-wins, so `[scan].roots`
# order is meaningful.
export def scan-projects [orgmap: record] {
    let roots = ($orgmap.scan.roots | each {|r| $r | path expand })

    $roots | each {|root|
        if not ($root | path exists) {
            print $"  WARN: scan root ($root) does not exist — skipping"
            return null
        }
        let workspace = ($root | path basename)
        ls $root
        | where {|d| $d.type == 'dir' }
        # Only directories that ARE git repos — a folder without `.git` is a
        # container (e.g. repo-os/repo-cosmic, which holds nested project
        # clones), not a project on its own. Filter pre-par-each so we don't
        # waste subprocess slots on non-repos.
        | where {|d| ($"($d.name)/.git" | path exists) }
        | par-each {|d|
            # Parallelize: each project requires a `git remote get-url origin`
            # subprocess (~10ms per repo, but ~70 repos serial = noticeable).
            let name = ($d.name | path basename)
            let gh_repo = (gh-repo-from-remote $d.name)
            let git_meta = (load-git-meta $d.name)
            {
                workspace: $workspace
                name: $name
                path: $d.name
                gh_repo: $gh_repo            # "org/repo" or null
                git_meta: $git_meta          # parsed .git-meta record or null
            }
        }
        | compact
    }
    | flatten
    | uniq-by name   # first-match dedupe across roots (scan.roots order wins)
}

# Synthesize project records for org repos that have no local clone in any
# scanned root. This pulls the "ghost" upstream projects into the same
# resolution pipeline as locally-scanned ones — overrides and gh fallback
# both apply, so the rendered list reflects the FULL org, not just what's
# checked out locally.
#
# Like scan-projects, blacklist is NOT applied — build.nu classifies them
# as 'blacklisted' so the report can show them. Single source of truth.
export def synth-upstream-projects [
    repos: list
    local_projects: list
    orgmap: record
] {
    let gh_org = $orgmap.scan.gh_org
    let local_gh_repos = ($local_projects | each {|p| $p.gh_repo } | compact)

    $repos | each {|r|
        let full = ($gh_org + '/' + $r.name)
        if ($full in $local_gh_repos) { return null }
        {
            workspace: null
            name: $r.name
            path: null
            gh_repo: $full
            git_meta: null
        }
    }
    | compact
}
