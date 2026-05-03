# emit/manifest.nu — snapshot-based change tracking.
#
# `monoregen write` saves a stripped-down snapshot of the rendered project
# list to a local manifest file. `monoregen report` reads it back and
# diffs against the current Picture so the user sees per-project added /
# removed / modified annotations since the last regen.
#
# The manifest is per-machine (gitignored alongside the README target) so
# each developer gets their own diff baseline relative to their own writes
# — survives across runs, doesn't pollute git history.
#
# Pure module — no internal monoregen deps. Operates on lists of project
# records (the `projects` field of the Picture).

# Subset of the resolved-project fields that matter for diffing — excludes
# derived/volatile noise (timestamps, sectioning meta, etc). Keeps the
# manifest small + the diff signal-to-noise high.
export def manifest-record [p: record] {
    {
        name: $p.name
        display_name: ($p.display_name | default '')
        section: $p.section
        stage: ($p.stage | default '')
        description: $p.description
        tagline: ($p.tagline | default '')
        tags: ($p.tags | default [])
        gh_repo: ($p.gh_repo | default '')
    }
}

# Save a manifest snapshot to disk. Creates parent dirs as needed. Caller
# typically passes only `status == 'rendered'` projects since shadow rows
# don't surface in the public README — but build.nu's full Picture works
# too, the diff just becomes noisier.
export def write-manifest [path: string, projects: list] {
    let target = ($path | path expand)
    let parent = ($target | path dirname)
    if not ($parent | path exists) { mkdir $parent }
    let snapshot = {
        projects: ($projects | each {|p| manifest-record $p } | sort-by name)
    }
    $snapshot | to json --indent 2 | save --force $target
    print $"  wrote manifest snapshot — ($target)"
}

# Load a previous manifest. Returns null when the file doesn't exist
# (first-run case) or fails to parse — diff-against-manifest treats both
# the same way: empty diff, "no baseline yet" branch.
export def load-manifest [path: string] {
    let target = ($path | path expand)
    if not ($target | path exists) { return null }
    try {
        open $target
    } catch { null }
}

# Compare current Picture projects against a loaded manifest snapshot.
# Returns { added, removed, modified, baseline } where:
#   added    = list of names new since last write
#   removed  = list of full prior records that are gone now
#   modified = list of { name, fields: [...] } indicating which fields shifted
#   baseline = number of projects in the manifest, or null if no manifest
#
# Field comparison covers section / stage / description / tagline /
# display_name / gh_repo. Tag set is compared order-insensitively.
export def diff-against-manifest [current: list, manifest: any] {
    if $manifest == null {
        return { added: [], removed: [], modified: [], baseline: null }
    }
    let last = ($manifest.projects | default [])
    let last_map = ($last | reduce --fold {} {|p, acc| $acc | upsert $p.name $p })
    let current_map = ($current | reduce --fold {} {|p, acc| $acc | upsert $p.name (manifest-record $p) })

    let added = (
        $current | each {|p|
            if (($last_map | get --optional $p.name) == null) {
                $p.name
            } else { null }
        }
        | compact
    )
    let removed = (
        $last | each {|p|
            if (($current_map | get --optional $p.name) == null) {
                $p
            } else { null }
        }
        | compact
    )
    let modified = (
        $current | each {|p|
            let old = ($last_map | get --optional $p.name)
            if $old == null { return null }
            let new = (manifest-record $p)
            let fields = ['section', 'stage', 'description', 'tagline', 'display_name', 'gh_repo']
            mut changes = []
            for f in $fields {
                let a = ($old | get --optional $f | default '')
                let b = ($new | get --optional $f | default '')
                if $a != $b { $changes = ($changes | append $f) }
            }
            # Tag set comparison (order-insensitive).
            let old_tags = (($old.tags | default []) | sort)
            let new_tags = (($new.tags | default []) | sort)
            if $old_tags != $new_tags { $changes = ($changes | append 'tags') }
            if ($changes | length) > 0 {
                { name: $p.name, fields: $changes }
            } else { null }
        }
        | compact
    )
    {
        added: $added
        removed: $removed
        modified: $modified
        baseline: ($manifest.projects | length)
    }
}

# Per-project change marker for the leftmost column of report rows.
# Returns a colored single-character cell of consistent width — '+' for
# added, '~' for modified, ' ' for unchanged.
export def change-mark [name: string, diff: record] {
    if ($name in $diff.added) {
        $"(ansi green_bold)+(ansi reset)"
    } else if (($diff.modified | each {|m| $m.name }) | any {|n| $n == $name }) {
        $"(ansi yellow_bold)~(ansi reset)"
    } else {
        ' '
    }
}
