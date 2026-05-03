# picture/resolve.nu — per-field resolution chains + tag computation.
#
# Each project carries raw provenance (path, gh_repo, git_meta) and the
# config carries the override/section/stage rules. resolve.nu walks them
# together to derive the final fields a project would render with.
#
# Resolution chains all follow the same pattern: try explicit override,
# then per-project metadata, then bulk config block, then null/default.
#
# Pure module — depends only on picture/orgmap.nu for normalize-stage.

use ./orgmap.nu *

# Description chain. Returns `{value, source}` so callers see both the
# resolved string and which tier supplied it. value is null when nothing
# in the chain produces a non-empty string; source is null in that case
# too. Source is one of: 'orgmap', '.git-meta', 'gh', or null.
#
# emit/report.nu uses .source to drive the ↑/■/☐ status icon; emit/readme.nu
# uses .value to populate the markdown table. One chain walk, two consumers.
export def resolve-description [
    project: record
    orgmap: record
    gh_descs: record
    gh_org: string
    gh_fallback: bool
] {
    # 1. orgmap override
    let override = ($orgmap.overrides? | default {} | get --optional $project.name)
    let from_override = ($override | default {} | get --optional description)
    if (($from_override | default '') | str length) > 0 {
        return { value: $from_override, source: 'orgmap' }
    }

    # 2. .git-meta
    let from_meta = ($project.git_meta | default {} | get --optional description)
    if (($from_meta | default '') | str length) > 0 {
        return { value: $from_meta, source: '.git-meta' }
    }

    # 3. gh repo description (only when remote points at the configured org and fallback enabled)
    if ($gh_fallback) and ($project.gh_repo != null) {
        let parts = ($project.gh_repo | split row '/')
        # Parens are non-optional — nu's `and` has lower precedence than `==`,
        # so `($parts | length) == 2 and $parts.0 == $gh_org` parses as
        # `($parts | length) == (2 and $parts.0) == $gh_org` which is nonsense.
        if (($parts | length) == 2) and ($parts.0 == $gh_org) {
            let repo_name = $parts.1
            let from_gh = ($gh_descs | get --optional $repo_name)
            if (($from_gh | default '') | str length) > 0 {
                return { value: $from_gh, source: 'gh' }
            }
        }
    }

    # 4. nothing
    { value: null, source: null }
}

# Tagline — the small italic subtitle under a project's bold name. Optional;
# null when neither override nor .git-meta supplies one.
export def resolve-tagline [project: record, orgmap: record] {
    let override = ($orgmap.overrides? | default {} | get --optional $project.name)
    let from_override = ($override | default {} | get --optional tagline)
    if (($from_override | default '') | str length) > 0 { return $from_override }
    let from_meta = ($project.git_meta | default {} | get --optional tagline)
    if (($from_meta | default '') | str length) > 0 { return $from_meta }
    null
}

# Display name override — what the rendered link/bold text actually shows.
# Falls back to the directory/repo name when neither override nor .git-meta
# supplies one.
export def resolve-display-name [project: record, orgmap: record] {
    let override = ($orgmap.overrides? | default {} | get --optional $project.name)
    let from_override = ($override | default {} | get --optional display_name)
    if (($from_override | default '') | str length) > 0 { return $from_override }
    let from_meta = ($project.git_meta | default {} | get --optional display_name)
    if (($from_meta | default '') | str length) > 0 { return $from_meta }
    null
}

# Lifecycle stage. Returns canonical name (research/beta/certified/...) or
# null. All returned values pass through normalize-stage so callers always
# see the canonical form regardless of the spelling in orgmap.toml. See
# orgmap.nu for the alias table (1/2/3/-1/-2 → canonical).
#
# Resolution chain:
#   1. [overrides.<name>].stage          — explicit per-project escape hatch
#   2. [sections.<ws>] inline "N:name"   — editorial assignment alongside section
#   3. <project>/.git-meta stage         — project-author-owned local file
#   4. [stages.<level>] bulk array       — broad lifecycle tagging
export def resolve-stage [project: record, orgmap: record] {
    let override = ($orgmap.overrides? | default {} | get --optional $project.name)
    let from_override = ($override | default {} | get --optional stage)
    if (($from_override | default '' | into string) | str length) > 0 { return (normalize-stage $from_override) }
    # Inline section prefix: scan all [sections.X] arrays for an entry like
    # "3:projectname". Lets the user tag stage alongside the section
    # listing without a separate block — handy for one-off editorial
    # decisions where stage and section are co-curated.
    let sections = ($orgmap.sections? | default {})
    for section_key in ($sections | columns) {
        for entry in ($sections | get $section_key) {
            let parsed = (parse-section-entry $entry)
            if $parsed.name == $project.name and $parsed.stage != null {
                return $parsed.stage
            }
        }
    }
    let from_meta = ($project.git_meta | default {} | get --optional stage)
    if (($from_meta | default '' | into string) | str length) > 0 { return (normalize-stage $from_meta) }
    # [stages] lookup: scan each level's array for this project's name. Each
    # level key is itself normalize-stage'd so users can write `[stages.1]`,
    # `[stages."1"]`, or `[stages.research]` interchangeably.
    let stages = ($orgmap.stages? | default {})
    for level in ($stages | columns) {
        let members = ($stages | get $level)
        if ($project.name in $members) { return (normalize-stage $level) }
    }
    null
}

# Resolution chain for which section a project renders under:
#   1. [overrides.<name>].section    — explicit per-project (escape hatch)
#   2. <project>/.git-meta section   — author-owned local file
#   3. [sections.<workspace>] array  — bulk membership; cleanest for
#                                     upstream-only and cross-workspace
#                                     groupings (e.g. all the ratatui-*
#                                     ports listed under one section here)
#   4. on-disk workspace default     — project's enclosing root dir
#   5. [scan].default_section        — catchall
export def resolve-section [project: record, orgmap: record] {
    let override = ($orgmap.overrides? | default {} | get --optional $project.name)
    let from_override = ($override | default {} | get --optional section)
    if (($from_override | default '') | str length) > 0 { return $from_override }
    let from_meta = ($project.git_meta | default {} | get --optional section)
    if (($from_meta | default '') | str length) > 0 { return $from_meta }
    # [sections] lookup: scan each section's array for this project's name.
    # First match wins; section keys must exist in [workspaces.<key>] for
    # the project to actually render. Each entry passes through
    # parse-section-entry so inline-stage prefixes ("3:foo") match by name.
    let sections = ($orgmap.sections? | default {})
    for section_key in ($sections | columns) {
        for entry in ($sections | get $section_key) {
            if (parse-section-entry $entry).name == $project.name {
                return $section_key
            }
        }
    }
    # On-disk workspace default — applies only to local projects.
    if ($project.workspace != null) {
        let workspace_cfg = ($orgmap.workspaces? | default {} | get --optional $project.workspace)
        if $workspace_cfg != null { return $project.workspace }
    }
    # Last-resort catchall for upstream-only / un-mapped projects.
    let default_section = ($orgmap.scan.default_section? | default '')
    if (($default_section | default '') | str length) > 0 { return $default_section }
    null
}

# Compute the set of tags that apply to a project — multiple can be true at
# once. These are independent signals (not a "first match wins" chain):
#   orgmap   — declared in orgmap.toml (listed in [sections] OR [overrides])
#   gh        — has an upstream GH repo in the configured org (regardless of
#               whether its description is populated; desc state is a quality
#               dimension, not a presence one)
#   local     — has a local clone in one of the scanned roots
#   .git-meta — project ships its own .git-meta file (author-owned metadata)
#
# Shadow projects = neither orgmap nor gh: declared nowhere and not pushed
# to a public repo. Filtered out of public render in build.nu.
# A project with `gh` ON but missing description = upstream exists, just no
# desc yet (renders with empty cell + ☐ status icon).
export def project-tags [project: record, orgmap: record, gh_descs: record, gh_org: string] {
    mut tags = []

    let in_sections = (
        ($orgmap.sections? | default {} | columns)
        | any {|k|
            ($orgmap.sections | get $k) | any {|e| (parse-section-entry $e).name == $project.name }
        }
    )
    let in_overrides = (($orgmap.overrides? | default {} | get --optional $project.name) != null)
    if $in_sections or $in_overrides { $tags = ($tags | append 'orgmap') }

    # gh: upstream exists in the configured org. We do NOT require a non-empty
    # GH description here — that's a metadata quality issue, separate from
    # whether the repo is publicly available.
    if ($project.gh_repo != null) {
        let parts = ($project.gh_repo | split row '/')
        if (($parts | length) == 2) and ($parts.0 == $gh_org) {
            $tags = ($tags | append 'gh')
        }
    }

    if ($project.path != null) { $tags = ($tags | append 'local') }
    if ($project.git_meta != null) { $tags = ($tags | append '.git-meta') }

    $tags
}
