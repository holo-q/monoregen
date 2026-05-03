# picture/orgmap.nu — config loading + workspace ordering + stage normalization.
#
# Leaf module of the picture/ tier — no internal dependencies. Owns:
#   - load-orgmap          parse the TOML config file at a user-supplied path
#   - workspace-order       resolve a workspace's display priority
#   - normalize-stage       fold numeric/string aliases to canonical stage names
#   - stage-emoji           plain emoji for HTML/markdown render
#   - stage-icon            ANSI-colored emoji for terminal report
#   - stage-rank            sort key (low = high priority)
#
# The variable name throughout monoregen is `orgmap` — matches the canonical
# config filename `orgmap.toml`. The config maps out an organization (today
# meaning a set of repos; later potentially other org-level concerns).

# Read the orgmap config from disk. Path may use `~` — `path expand` handles
# the home dir. Errors loudly when the file is missing, since every command
# ultimately depends on this load.
export def load-orgmap [path: string] {
    let target = ($path | path expand)
    if not ($target | path exists) {
        error make { msg: $"orgmap not found at ($target)" }
    }
    open $target
}

# Workspace display order — uses three-tier resolution so the user can control
# sequence by hand-arranging the [sections] block in orgmap.toml:
#   1. [workspaces.<key>].order        — explicit override (any integer)
#   2. position of <key> in [sections] — TOML preserves insertion order,
#                                        which nu's `columns` exposes
#   3. 999 fallback                    — sorts last when neither is set
export def workspace-order [orgmap: record, key: string] {
    let meta = ($orgmap.workspaces | get --optional $key | default {})
    let explicit = ($meta | get --optional order)
    if $explicit != null { return $explicit }
    let sections_keys = ($orgmap.sections? | default {} | columns)
    let matches = ($sections_keys | enumerate | where {|e| $e.item == $key })
    if ($matches | length) > 0 { return $matches.0.index }
    999
}

# Numeric / shorthand stage aliases. The canonical names ("research" / "beta"
# / "certified" / "hazard-low" / "hazard-high" / "archived") remain the keys
# everywhere internally; this map lets the user spell them more tersely in
# orgmap.toml — handy for `[overrides.<name>].stage = 1` and bulk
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
        '0'                   => null         # explicit no-stage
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

# Canonical stage names — used to validate that a section-entry prefix
# is actually a stage and not a leading colon-bearing project name.
const VALID_STAGES = ['research' 'beta' 'certified' 'hazard-low' 'hazard-high' 'archived']

# Parse a single entry from a [sections.X] array. Supports two forms:
#   "compoet"        → { name: "compoet", stage: null }
#   "0:compoet"      → { name: "compoet", stage: null }          (explicit no-stage)
#   "3:compoet"      → { name: "compoet", stage: "certified" }   (numeric alias)
#   "research:foo"   → { name: "foo",     stage: "research" }    (canonical)
#   "abc:foo"        → { name: "abc:foo", stage: null }          (unknown prefix → entry is the name)
#
# `0:` is the visual-uniformity sigil — splits the prefix off cleanly so
# the block stays column-aligned while contributing no stage info (chain
# falls through to .git-meta / other tiers as if there were no prefix).
# The actual stage values: 1/2/3 (research/beta/certified), -1/-2
# (hazard-low/high), archived, or the canonical names spelled out.
#
# resolve-stage treats inline prefix as a tier between override and .git-meta.
export def parse-section-entry [entry: string] {
    let colon_idx = ($entry | str index-of ':')
    if $colon_idx < 0 { return { name: $entry, stage: null } }
    let prefix = ($entry | str substring 0..($colon_idx - 1))
    let rest = ($entry | str substring ($colon_idx + 1)..)
    # `0:` is the explicit no-stage sigil — recognized as a valid prefix
    # split, contributes no stage info.
    if $prefix == '0' { return { name: $rest, stage: null } }
    let normalized = (normalize-stage $prefix)
    if $normalized in $VALID_STAGES {
        { name: $rest, stage: $normalized }
    } else {
        { name: $entry, stage: null }
    }
}
