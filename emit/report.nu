# emit/report.nu — diagnostic terminal output.
#
# Pretty-prints the Picture as a colorful, sectioned, status-iconned
# report — every project enumerated under its natural section with:
#   ↑   has GH upstream (linked + bold in README)
#   ■   orgmap-declared, has description (bold-no-link with desc)
#   ☐   orgmap-declared, no description (bold-no-link, empty cell)
#   ·   shadow — neither orgmap nor gh, name struck-through, not rendered
#
# Plus a top-level counter, legend, manifest-diff summary, and trailing
# blocks for no-section / blacklisted entries. This is the user's at-a-
# glance "what would render if I ran write right now, and what changed
# since last time".
#
# Pure consumer of Picture + diff record from emit/manifest.nu. Reads:
#   .projects                    every project, status filtered for display
#   .orgmap                      legend / config-driven labels
#   .scan_meta.gh_org            org name in legend strings

use ../picture/orgmap.nu *
use ./manifest.nu *

# Build the per-row shape used by the section listing — adds a couple of
# display-only fields to each Picture project: `where` (workspace or
# 'upstream-only') and `display_path` (filesystem path or github.com URL).
def report-rows [picture: record] {
    $picture.projects | each {|p|
        let where_str = ($p.workspace | default 'upstream-only')
        # Display path: prefer the local filesystem path when the project is
        # cloned, otherwise use the github.com URL — gives the user one
        # peripheral-vision string they can read or paste to navigate to
        # wherever the project ACTUALLY lives.
        let display_path = if $p.path != null {
            ($p.path | str replace ($env.HOME) '~')
        } else if $p.gh_repo != null {
            'github.com/' + $p.gh_repo
        } else {
            $where_str
        }
        $p | upsert where $where_str | upsert display_path $display_path
    }
}

# Top-level entry — prints the full diagnostic report. Takes the Picture
# (from picture/build.nu) and a diff record (from emit/manifest.nu's
# diff-against-manifest). Outputs to stdout via `print`.
export def print-report [picture: record, diff: record] {
    let orgmap = $picture.orgmap
    let gh_org = $picture.scan_meta.gh_org
    let report = (report-rows $picture)
    let total = ($report | length)
    let groups = ($report | group-by status)
    let n_rendered    = ($groups | get --optional rendered | default [] | length)
    let n_shadow      = ($groups | get --optional shadow | default [] | length)
    let n_no_section  = ($groups | get --optional no-section | default [] | length)
    let n_blacklist   = ($groups | get --optional blacklisted | default [] | length)
    # Sub-tier breakdown of the rendered bucket — mirrors the per-section icons.
    let rendered_rows = ($groups | get --optional rendered | default [])
    let n_up    = ($rendered_rows | where {|p| 'gh' in ($p.tags | default []) } | length)
    let n_full  = ($rendered_rows | where {|p| (not ('gh' in ($p.tags | default []))) and ($p.description_source != null) } | length)
    let n_empty = ($rendered_rows | where {|p| (not ('gh' in ($p.tags | default []))) and ($p.description_source == null) } | length)

    let div_top = (ansi cyan) ++ '════════════════════════════════════════════════════════════════════' ++ (ansi reset)
    let div_section = (ansi dark_gray)

    print ''
    print $div_top
    print $"  (ansi cyan_bold)monoregen status(ansi reset) — (ansi white_bold)($total)(ansi reset) projects scanned for org (ansi cyan)($gh_org)(ansi reset)"
    print $div_top
    print $"  (ansi white_bold)↑(ansi reset) upstream:    (ansi white_bold)($n_up)(ansi reset)     (ansi dark_gray)\(linked, has GH repo\)(ansi reset)"
    print $"  (ansi dark_gray)■(ansi reset) declared:    (ansi dark_gray)($n_full)(ansi reset)     (ansi dark_gray)\(orgmap, no upstream, has desc\)(ansi reset)"
    print $"  (ansi dark_gray)☐(ansi reset) empty-cell:  (ansi dark_gray)($n_empty)(ansi reset)     (ansi dark_gray)\(orgmap, no upstream, no desc — supply via override / .git-meta / push\)(ansi reset)"
    print $"  (ansi dark_gray)·(ansi reset) shadow:      (ansi dark_gray)($n_shadow)(ansi reset)     (ansi dark_gray)\(neither orgmap nor gh — invisible to the public\)(ansi reset)"
    print $"  (ansi red)✗(ansi reset) no section:  (ansi red_bold)($n_no_section)(ansi reset)"
    print $"  (ansi dark_gray)⊘(ansi reset) blacklisted: (ansi dark_gray)($n_blacklist)(ansi reset)"
    let gh_fallback_on = ($orgmap.scan.gh_fallback? | default false)
    if not $gh_fallback_on {
        print ''
        print $"  (ansi yellow)○ gh_fallback disabled in orgmap.scan(ansi reset) (ansi dark_gray)— GH descriptions ignored, every desc must come from override or .git-meta(ansi reset)"
    }

    # Diff summary against last `write` manifest. Surfaced once at the
    # top so the user can scan-detect "what changed since I last regen'd".
    if $diff.baseline != null {
        let n_added = ($diff.added | length)
        let n_modified = ($diff.modified | length)
        let n_removed = ($diff.removed | length)
        if ($n_added + $n_modified + $n_removed) > 0 {
            print ''
            print $"  (ansi green_bold)+(ansi reset) added:        (ansi green_bold)($n_added)(ansi reset)  (ansi dark_gray)\(rendered for the first time since last write\)(ansi reset)"
            print $"  (ansi yellow_bold)~(ansi reset) modified:     (ansi yellow_bold)($n_modified)(ansi reset)  (ansi dark_gray)\(section/stage/description/tags shifted\)(ansi reset)"
            print $"  (ansi red_bold)−(ansi reset) removed:      (ansi red_bold)($n_removed)(ansi reset)  (ansi dark_gray)\(was in last manifest, now absent\)(ansi reset)"
            if $n_removed > 0 {
                for r in ($diff.removed | sort-by name) {
                    print $"      (ansi red_bold)−(ansi reset) (ansi red)($r.name)(ansi reset)  (ansi dark_gray)\(was in section ($r.section)\)(ansi reset)"
                }
            }
        }
    } else {
        print ''
        print $"  (ansi dark_gray)\(no manifest yet — run `monoregen write` to baseline; subsequent reports will telegraph diffs\)(ansi reset)"
    }
    print ''
    print $"($div_section)── (ansi reset)(ansi cyan_bold)LEGEND(ansi reset) ($div_section)────────────────────────────────────────────────────────(ansi reset)"
    print $"  (ansi yellow)🚧 research(ansi reset)     (ansi dark_gray)early stage / construction — expect breaking changes(ansi reset)"
    print $"  (ansi green)🌱 beta(ansi reset)         (ansi dark_gray)usable, not yet stabilized(ansi reset)"
    print $"  (ansi cyan_bold)🔺 certified(ansi reset)    (ansi dark_gray)production-ready, stamp of approval(ansi reset)"
    print $"  (ansi yellow)⛔ hazard-low(ansi reset)   (ansi dark_gray)engage with caution — minor risks \(cognitive, technical, etc.\)(ansi reset)"
    print $"  (ansi red_bold)☠️ hazard-high(ansi reset)  (ansi dark_gray)dangerous — major risk; informed-consent territory(ansi reset)"
    print $"  (ansi dark_gray)🗄️  archived(ansi reset)    (ansi dark_gray)no longer maintained — kept for historical reference(ansi reset)"
    print ''
    print $"  (ansi dark_gray)Tag chips — independent flags, multiple can apply per row:(ansi reset)"
    print $"  (ansi green)orgmap(ansi reset)          (ansi dark_gray)declared in orgmap.toml \(announced to the public\)(ansi reset)"
    print $"  (ansi blue)gh(ansi reset)              (ansi dark_gray)public github.com/($gh_org)/<name> repo(ansi reset)"
    print $"  (ansi purple)local(ansi reset)           (ansi dark_gray)cloned into one of the scanned roots(ansi reset)"
    print $"  (ansi yellow).git-meta(ansi reset)        (ansi dark_gray)project ships its own .git-meta file(ansi reset)"
    print $"  (ansi dark_gray)A row tagged [orgmap] without [gh] = announced project — declared but not yet upstream(ansi reset)"
    print ''
    print $"  (ansi dark_gray)Status icon — picks the rendering tier in the public README:(ansi reset)"
    print $"  (ansi white_bold)↑(ansi reset)  (ansi dark_gray)upstream exists \(gh ON\) — renders bold + linked to github.com/($gh_org)/<name>(ansi reset)"
    print $"  (ansi dark_gray)■(ansi reset)  (ansi dark_gray)orgmap-declared, no upstream, has description — bold-no-link with desc cell(ansi reset)"
    print $"  (ansi dark_gray)☐(ansi reset)  (ansi dark_gray)orgmap-declared, no upstream, no description — bold-no-link, empty desc cell(ansi reset)"
    print $"  (ansi dark_gray)·(ansi reset)  (ansi dark_gray)shadow — neither orgmap nor gh; struck-through name; NEVER appears in the public README(ansi reset)"
    print ''
    print $"  (ansi cyan_bold)→ section(ansi reset)       (ansi dark_gray)project moved out of its on-disk workspace via [overrides.<name>].section(ansi reset)"
    print $"  (ansi dark_gray)→ section(ansi reset)       (ansi dark_gray)\(dim arrow\) upstream-only project routed to its target section(ansi reset)"
    print ''

    # Walk workspaces in display order; show every project that lands in
    # each section regardless of status (rendered or shadow).
    let ws_order = (
        $orgmap.workspaces
        | transpose key meta
        | sort-by {|w| workspace-order $orgmap $w.key }
        | each {|w| $w.key }
    )
    let by_section = ($report | where status in ['rendered' 'shadow'] | group-by section)

    print $"($div_section)── (ansi reset)(ansi cyan_bold)SECTIONS(ansi reset) (ansi dark_gray)\(rendered + shadow, in natural section order\)(ansi reset)($div_section)(ansi reset)"
    print ''
    for ws in $ws_order {
        let in_section = ($by_section | get --optional $ws | default [])
        if ($in_section | length) > 0 {
            # Sort: gh-upstream rows first (the ones that actually carry an
            # href in the rendered README), then no-upstream rows. Within
            # each tier: stage rank (certified > beta > research > unstaged)
            # then alphabetical by name.
            let by_state = {|p|
                let has_gh = ('gh' in ($p.tags | default []))
                let has_desc = ($p.description_source != null)
                let is_shadow = ($p.status == 'shadow')
                # Four tiers — same order as the icon ladder ↑ ■ ☐ shadow.
                let tier = if $is_shadow { 3 } else if $has_gh { 0 } else if $has_desc { 1 } else { 2 }
                [$tier (stage-rank ($p.stage | default null)) ($p.name | str downcase)]
            }
            let entries = ($in_section | sort-by $by_state)
            let title = (
                $orgmap.workspaces
                | get $ws
                | get --optional display_name
                | default $ws
            )
            # Four-state rollup — every section has at most four buckets.
            # Counts only render when non-zero so the heading stays scannable.
            let rendered = ($entries | where status == 'rendered')
            let s_n_up    = ($rendered | where {|p| 'gh' in ($p.tags | default []) } | length)
            let s_n_full  = ($rendered | where {|p| (not ('gh' in ($p.tags | default []))) and ($p.description_source != null) } | length)
            let s_n_empty = ($rendered | where {|p| (not ('gh' in ($p.tags | default []))) and ($p.description_source == null) } | length)
            let s_n_shadow = ($entries | where status == 'shadow' | length)
            let chunk_up     = if $s_n_up     > 0 { $"(ansi yellow_bold)↑ ($s_n_up)(ansi reset)" }     else { '' }
            let chunk_full   = if $s_n_full   > 0 { $"(ansi cyan_bold)■ ($s_n_full)(ansi reset)" }     else { '' }
            let chunk_empty  = if $s_n_empty  > 0 { $"(ansi yellow)☐ ($s_n_empty)(ansi reset)" }       else { '' }
            let chunk_shadow = if $s_n_shadow > 0 { $"(ansi dark_gray)shadow ($s_n_shadow)(ansi reset)" } else { '' }
            let pieces = ([$chunk_up $chunk_full $chunk_empty $chunk_shadow] | where {|c| ($c | str length) > 0 })
            let counts = $"(ansi dark_gray)\((ansi reset)($pieces | str join $' (ansi dark_gray)·(ansi reset) ')(ansi dark_gray)\)(ansi reset)"
            print $"  (ansi cyan)($ws)(ansi reset)  → (ansi cyan_bold)($title)(ansi reset)  ($counts)"
            # Tag matrix — fixed 4-column on/off grid. Each tag word lives in
            # a stable column slot so rows align vertically. The word is
            # ALWAYS rendered (never replaced) so the eye can read it; the
            # styling alone signals state:
            #   ON  = colored bright word
            #   OFF = dim gray + strikethrough word
            let render_tags = {|tags|
                # Strikethrough = ANSI code 9 ("crossed-out"). Nu's ansi
                # builtin doesn't expose a name for it, so we emit the raw
                # `ESC[9m` sequence via `ansi --escape '9m'`.
                let strike = (ansi --escape '9m')
                let cell = {|tag, word, color|
                    if ($tag in $tags) {
                        $"($color)($word)(ansi reset)"
                    } else {
                        $"(ansi dark_gray)($strike)($word)(ansi reset)"
                    }
                }
                let o = (do $cell 'orgmap'    'orgmap'    (ansi green))
                let g = (do $cell 'gh'        'gh'        (ansi blue))
                let l = (do $cell 'local'     'local'     (ansi purple))
                let m = (do $cell '.git-meta' '.git-meta' (ansi yellow))
                $"($o) ($g) ($l) ($m)"
            }
            # Column widths precomputed from the longest values in the entire
            # report (cross-section), +1 char of breathing room. Padding
            # happens BEFORE colorization so ANSI escapes don't throw off
            # the visible column alignment.
            let visible = ($report | where status in ['rendered' 'shadow'])
            let NAME_W = (($visible | each {|p| $p.name | str length } | math max | default 0) + 1)
            let PATH_W = (($visible | each {|p| $p.display_path | str length } | math max | default 0) + 1)
            let strike = (ansi --escape '9m')
            for p in $entries {
                let move_chunk = if $p.where != $p.section and $p.where != 'upstream-only' {
                    $"  (ansi cyan_bold)→ ($p.section)(ansi reset)"
                } else if $p.where == 'upstream-only' {
                    $"  (ansi dark_gray)→ ($p.section)(ansi reset)"
                } else { '' }
                let stg = (stage-icon $p.stage)
                let chips = (do $render_tags $p.tags)
                let name_pad = ($p.name | fill --alignment left --width $NAME_W)
                let path_pad = ($p.display_path | fill --alignment left --width $PATH_W)
                let chg = (change-mark $p.name $diff)
                # Status icon — picks up the rendering tier; icon color always
                # tracks the name label so the row reads as a single unit:
                #   ↑ + bright bold name  → has GH upstream, public-linked
                #   ■ + dim name          → orgmap-declared, has desc, no link
                #   ☐ + dim name          → orgmap-declared, no desc, no link
                #   shadow                → name struck through, not in markdown
                let has_gh = ('gh' in ($p.tags | default []))
                let has_desc = ($p.description_source != null)
                let is_shadow = ($p.status == 'shadow')
                let name_color = if $has_gh { (ansi white_bold) } else { (ansi dark_gray) }
                let icon = if $is_shadow {
                    $"(ansi dark_gray)·(ansi reset)"
                } else if $has_gh {
                    $"($name_color)↑(ansi reset)"
                } else if $has_desc {
                    $"($name_color)■(ansi reset)"
                } else {
                    $"($name_color)☐(ansi reset)"
                }
                let name_html = if $is_shadow {
                    let name_len = ($p.name | str length)
                    let name_trailing = ($name_pad | str substring $name_len..)
                    $"(ansi dark_gray)($strike)($p.name)(ansi reset)($name_trailing)"
                } else {
                    $"($name_color)($name_pad)(ansi reset)"
                }
                print $"    ($chg)  ($chips)  ($stg)  ($icon) ($name_html)  (ansi dark_gray)($path_pad)(ansi reset)($move_chunk)"
            }
            print ''
        }
    }

    # Skipped — no section (rare; means default_section also unset).
    let no_section = ($groups | get --optional no-section | default [] | sort-by where name)
    if ($no_section | length) > 0 {
        print $"($div_section)── (ansi reset)(ansi red_bold)NO SECTION(ansi reset) ($div_section)────────────────────────────────────────────────────(ansi reset)"
        for p in $no_section {
            print $"    (ansi red)✗(ansi reset) (ansi red)($p.name)(ansi reset)  (ansi dark_gray)($p.display_path)(ansi reset)"
        }
        print ''
    }

    # Blacklisted (informational).
    let blacklisted = ($groups | get --optional blacklisted | default [] | sort-by where name)
    if ($blacklisted | length) > 0 {
        print $"($div_section)── (ansi reset)(ansi dark_gray)BLACKLISTED(ansi reset) ($div_section)───────────────────────────────────────────────────(ansi reset)"
        for p in $blacklisted {
            print $"    (ansi dark_gray)⊘(ansi reset) (ansi dark_gray)($p.name)(ansi reset)  (ansi dark_gray)($p.display_path)(ansi reset)"
        }
        print ''
    }
}
