# emit/sync.nu — rewrite the [sections] block of orgmap.toml itself.
#
# The asymmetric emitter: writes BACK to a source. After sync, every
# upstream project has an explicit section assignment in the config —
# no more relying on workspace-default magic for layout. The [sections]
# block doubles as an editorial sort tool (render-projects-section uses
# array index as a tiebreaker), so preserving user-curated order across
# syncs matters.
#
# Sync inscribes UPSTREAM-ONLY — projects that have a public github.com
# presence in the configured org. Local shadow repos (no remote, or
# remote pointing elsewhere) are deliberately excluded so orgmap.toml
# stays clean and only catalogs publicly-discoverable work. Shadows
# still surface in `monoregen report` for local-state awareness — but
# they don't auto-pollute the org's public-facing source of truth.
#
# Pure consumer of Picture. Reads `.projects` (filters to gh_repo in org)
# + `.orgmap.workspaces` (display order) + `.orgmap.sections` (existing
# user order, preserved).

use ../picture/orgmap.nu *

const SYNC_BEGIN = '# <SYNCED-SECTIONS-BEGIN — managed by `monoregen sync`>'
const SYNC_END = '# <SYNCED-SECTIONS-END>'

# Build the new [sections] block as a TOML-formatted string. Pure
# transform — no I/O. Returns a multi-line string ready for splicing
# between the SYNC markers.
export def build-sections-block [picture: record] {
    let orgmap = $picture.orgmap
    let gh_org = $picture.scan_meta.gh_org

    # Filter: keep only projects whose gh_repo points at the configured
    # org and which have a resolved section. Blacklisted entries are
    # already filtered by build-picture (status='blacklisted'), but we
    # also drop any without a valid gh org assignment as a safety net.
    let resolved = (
        $picture.projects | each {|p|
            if ($p.status == 'blacklisted') { return null }
            if ($p.gh_repo == null) { return null }
            let parts = ($p.gh_repo | split row '/')
            if not ((($parts | length) == 2) and ($parts.0 == $gh_org)) { return null }
            if ($p.section == null) { return null }
            { name: $p.name, section: $p.section }
        }
        | compact
    )
    let by_section = ($resolved | group-by section)

    # Workspace order — explicit `[workspaces.X].order` wins, then the
    # natural position of X in the existing [sections] block, fallback 999.
    let ws_keys = (
        $orgmap.workspaces
        | transpose key meta
        | sort-by {|w| workspace-order $orgmap $w.key }
        | each {|w| $w.key }
    )

    # Preserve user-curated order AND inline stage prefixes: each existing
    # entry parses to {name, stage}; we match by name against the resolved
    # set but write back the original entry string (so "3:compoet" survives
    # through sync, retaining its inline stage assignment). New entries
    # added since the last sync get appended bare-named — the user can
    # promote them to "N:name" form by hand if they want stage tagging.
    let existing_sections = ($orgmap.sections? | default {})
    let blocks = (
        $ws_keys | each {|ws|
            let resolved_set = ($by_section | get --optional $ws | default [] | each {|e| $e.name } | uniq)
            if ($resolved_set | length) == 0 { return null }
            let prev_order = ($existing_sections | get --optional $ws | default [])
            # Map each prior entry through parse-section-entry — preserve
            # the original string (with prefix) when we keep an entry.
            let prev_parsed = ($prev_order | each {|e|
                let p = (parse-section-entry $e)
                { name: $p.name, original: $e }
            })
            let prev_names = ($prev_parsed | each {|p| $p.name })
            # Step 1: keep prev-order entries (with prefix) that still resolve.
            let kept = ($prev_parsed | where {|p| $p.name in $resolved_set } | each {|p| $p.original })
            # Step 2: new entries (in resolved_set, not in prev) — sorted
            # alphabetical, appended at end without stage prefix.
            let new_entries = ($resolved_set | where {|n| not ($n in $prev_names) } | sort)
            let entries = ($kept | append $new_entries)
            let lines = ($entries | each {|e| ('    "' + $e + '",') } | str join "\n")
            ($ws + ' = [' + "\n" + $lines + "\n" + ']')
        }
        | compact
    )

    let body = ($blocks | str join "\n")
    ('[sections]' + "\n" + $body)
}

# Top-level emit — splice the new [sections] block between SYNC markers
# in the orgmap.toml file. The orgmap path is the user-supplied config
# file path (passed in explicitly because Picture only carries the
# parsed contents, not the source path).
#
# Errors out loudly when the markers are missing — sync's contract is
# "you tell me where to put it", and a marker-less file means the user
# hasn't set up the splice anchors yet.
export def write-sync [picture: record, orgmap_path: string] {
    let target = ($orgmap_path | path expand)
    print '  rebuilding [sections] block...'
    let new_block = (build-sections-block $picture)
    let raw = (open --raw $target | decode utf-8)
    if not ($raw | str contains $SYNC_BEGIN) {
        error make { msg: $"orgmap.toml missing ($SYNC_BEGIN) marker — add markers around the [sections] block first" }
    }
    # Splice between markers (split-and-rejoin to avoid regex escaping).
    let parts_begin = ($raw | split row $SYNC_BEGIN)
    let before = $parts_begin.0
    let after_begin = ($parts_begin | skip 1 | str join $SYNC_BEGIN)
    let parts_end = ($after_begin | split row $SYNC_END)
    let after = ($parts_end | skip 1 | str join $SYNC_END)
    let new_content = $"($before)($SYNC_BEGIN)\n($new_block)\n($SYNC_END)($after)"
    $new_content | save --force $target
    let n_projects = ($new_block | lines | where ($it | str starts-with '    "') | length)
    print $"  inscribed ($n_projects) projects across the [sections] block"
    print $"  wrote ($target)"
}
