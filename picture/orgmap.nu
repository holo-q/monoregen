# picture/orgmap.nu — config loading + workspace ordering + stage normalization.
#
# Leaf module of the picture/ tier — no internal dependencies. Owns:
#   - load-repomap          parse the TOML config file at a user-supplied path
#   - workspace-order       resolve a workspace's display priority
#   - normalize-stage       fold numeric/string aliases to canonical stage names
#   - stage-emoji           plain emoji for HTML/markdown render
#   - stage-icon            ANSI-colored emoji for terminal report
#   - stage-rank            sort key (low = high priority)
#
# The variable name throughout the package is `repomap` — matches the canonical
# config filename (`repomap.toml`). The earlier holo-q-only term was "orgmap";
# this file's name is kept for human navigation but the contents have been
# renamed everywhere.

# Read the repomap config from disk. Path may use `~` — `path expand` handles
# the home dir. Errors loudly when the file is missing, since every command
# ultimately depends on this load.
export def load-repomap [path: string] {
    let target = ($path | path expand)
    if not ($target | path exists) {
        error make { msg: $"repomap not found at ($target)" }
    }
    open $target
}

# Workspace display order — uses three-tier resolution so the user can control
# sequence by hand-arranging the [sections] block in repomap.toml:
#   1. [workspaces.<key>].order        — explicit override (any integer)
#   2. position of <key> in [sections] — TOML preserves insertion order,
#                                        which nu's `columns` exposes
#   3. 999 fallback                    — sorts last when neither is set
export def workspace-order [repomap: record, key: string] {
    let meta = ($repomap.workspaces | get --optional $key | default {})
    let explicit = ($meta | get --optional order)
    if $explicit != null { return $explicit }
    let sections_keys = ($repomap.sections? | default {} | columns)
    let matches = ($sections_keys | enumerate | where {|e| $e.item == $key })
    if ($matches | length) > 0 { return $matches.0.index }
    999
}

# Numeric / shorthand stage aliases. The canonical names ("research" / "beta"
# / "certified" / "hazard-low" / "hazard-high" / "archived") remain the keys
# everywhere internally; this map lets the user spell them more tersely in
# repomap.toml — handy for `[overrides.<name>].stage = 1` and bulk
# `[stages.1] = [...]`. Aliases are applied before any stage→emoji /
# stage→rank lookup so the rest of the pipeline sees only canonical names.
#
# Layout follows the lifecycle direction:
#   3 ↑ certified  (production-ready — top of the maturity ladder)
#   2 ↑ beta
#   1 ↑ research
#   0   (no stage — null)
#  -1 ↓ hazard-low
#  -2 ↓ hazard-high
export def normalize-stage [stage: any] {
    if $stage == null { return null }
    let s = ($stage | into string)
    match $s {
        '1'   | 'research'    => 'research'
        '2'   | 'beta'        => 'beta'
        '3'   | 'certified'   => 'certified'
        '-1'  | 'hazard-low'  => 'hazard-low'
        '-2'  | 'hazard-high' => 'hazard-high'
        'archived'            => 'archived'
        ''                    => null
        _                     => $s
    }
}

# Plain-emoji form of the stage badge, used inside HTML table cells in
# the rendered README (no ANSI color — terminal escapes would print as
# raw `[33m` chars on github.com). Empty string when stage is unset.
export def stage-emoji [stage: any] {
    match $stage {
        'research'    => '🚧'
        'beta'        => '🌱'
        'certified'   => '🔺'
        'hazard-low'  => '⛔'
        'hazard-high' => '☠️'
        'archived'    => '🗄️'
        _             => ''
    }
}

# Two-cell icon for stage badges in the terminal report — ANSI-colored emoji.
# Empty cells (two spaces) when no stage is set so column alignment holds
# across rows.
export def stage-icon [stage: any] {
    match $stage {
        'research'  => $"(ansi yellow)🚧(ansi reset)"
        'beta'      => $"(ansi green)🌱(ansi reset)"
        'certified' => $"(ansi cyan_bold)🔺(ansi reset)"
        _           => '  '
    }
}

# Stage ordering for sort: certified ranks highest (0), then beta, then
# research. Hazards come next (low → high) — still active but engage with
# caution, kept visible above the archived tier. Archived sinks toward
# the bottom; unstaged is last. Lower numbers sort first.
export def stage-rank [stage: any] {
    match $stage {
        'certified'   => 0
        'beta'        => 1
        'research'    => 2
        'hazard-low'  => 3
        'hazard-high' => 4
        'archived'    => 5
        _             => 6
    }
}
