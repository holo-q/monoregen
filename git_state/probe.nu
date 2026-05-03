# git_state/probe.nu — per-repo git state probe (data layer).
#
# The git-state pipeline is a side door — it doesn't share data with the
# main Picture. `monoregen git` walks the same scan roots as the main
# pipeline but asks a different question per project: what's the git
# state vs upstream? Branch, ahead/behind counts, dirty count, last
# commit age.
#
# Pure data layer: scan + ~4 git subprocess calls per project. Render
# happens in git_state/render.nu.

use ../picture/scan.nu *

# Compress git's relative-date output ("7 months ago") into a tight
# 2-3 char form so it fits a fixed-width column. Maps the unit word to
# a single-letter (or two-letter, for months) abbreviation.
export def abbreviate-age [age: string] {
    if ($age | str length) == 0 { return '' }
    let parts = ($age | split row ' ')
    if ($parts | length) < 2 { return $age }
    let n = $parts.0
    let unit = $parts.1
    let abbrev = match $unit {
        'second' | 'seconds' => 's'
        'minute' | 'minutes' => 'm'
        'hour'   | 'hours'   => 'h'
        'day'    | 'days'    => 'd'
        'week'   | 'weeks'   => 'w'
        'month'  | 'months'  => 'mo'
        'year'   | 'years'   => 'y'
        _                    => ''
    }
    if ($abbrev | str length) == 0 { return $age }
    $"($n)($abbrev)"
}

# Probe one repo for branch / ahead-behind / dirty / last-commit-age.
# Returns a record with all four fields; safe defaults when the repo
# has no upstream configured or no commits yet.
export def fetch-git-state [path: string] {
    # Branch (empty string when in detached HEAD).
    let branch = (
        (git -C $path branch --show-current | complete)
        | get stdout | str trim
    )
    # Remote tracking — exit_code != 0 means no upstream configured.
    let upstream_res = (git -C $path rev-parse --abbrev-ref '@{upstream}' | complete)
    let has_upstream = ($upstream_res.exit_code == 0)
    let ahead_behind = if $has_upstream {
        let res = (git -C $path rev-list --left-right --count 'HEAD...@{upstream}' | complete)
        if $res.exit_code == 0 {
            let parts = ($res.stdout | str trim | split row "\t")
            if (($parts | length) >= 2) {
                { ahead: ($parts.0 | into int), behind: ($parts.1 | into int) }
            } else {
                { ahead: 0, behind: 0 }
            }
        } else {
            { ahead: 0, behind: 0 }
        }
    } else {
        { ahead: 0, behind: 0 }
    }
    # Uncommitted-change count from porcelain output (one line per change).
    let dirty_res = (git -C $path status --porcelain | complete)
    let dirty = if $dirty_res.exit_code == 0 {
        let lines = ($dirty_res.stdout | str trim | lines)
        if ($lines | length) == 1 and $lines.0 == '' { 0 } else { ($lines | length) }
    } else { 0 }
    # Last commit age — human-readable ("3 days ago", "2h ago", …).
    let age_res = (git -C $path log -1 --format='%cr' | complete)
    let age = if $age_res.exit_code == 0 { $age_res.stdout | str trim } else { '' }
    {
        branch: $branch
        has_upstream: $has_upstream
        ahead: $ahead_behind.ahead
        behind: $ahead_behind.behind
        dirty: $dirty
        age: $age
    }
}

# Walk every local project (via picture/scan.nu) and probe each for git
# state. Parallelized — each project = ~4 git subprocess calls; 70 repos
# serial would be ~10s, par-each crunches it in 1-2s. Returns one record
# per project with classification state in `.state`:
#   no-git / no-remote / dirty / dirty+diverged / diverged / ahead /
#   behind / clean
export def probe-projects [orgmap: record] {
    print '  scanning local projects for git state...'
    let projects = (scan-projects $orgmap)
    print $"  ($projects | length) projects to probe"
    $projects | par-each {|p|
        if not (($p.path | path join '.git') | path exists) {
            return {
                workspace: $p.workspace
                name: $p.name
                path: ($p.path | str replace ($env.HOME) '~')
                state: 'no-git'
                branch: null
                ahead: 0
                behind: 0
                dirty: 0
                age: null
            }
        }
        let s = (fetch-git-state $p.path)
        # Nu requires `} else if` on the same line — multiline else-if chains
        # don't parse. Keep the whole ladder on one logical line via parens.
        let state = (
            if (not $s.has_upstream) { 'no-remote' } else if (($s.dirty > 0) and (($s.ahead > 0) or ($s.behind > 0))) { 'dirty+diverged' } else if ($s.dirty > 0) { 'dirty' } else if (($s.ahead > 0) and ($s.behind > 0)) { 'diverged' } else if ($s.ahead > 0) { 'ahead' } else if ($s.behind > 0) { 'behind' } else { 'clean' }
        )
        {
            workspace: $p.workspace
            name: $p.name
            path: ($p.path | str replace ($env.HOME) '~')
            state: $state
            branch: $s.branch
            ahead: $s.ahead
            behind: $s.behind
            dirty: $s.dirty
            age: $s.age
        }
    }
}
