# git_state/render.nu — terminal output for the git-state probe.
#
# Pretty-prints the per-repo state list from probe.nu as a sectioned
# colorful report. Top counter (ahead/behind/dirty/diverged/clean/etc),
# then one block per state with rows showing counts + branch + age +
# name + path.
#
# Pure consumer of the probe-projects output — no internal monoregen
# deps beyond abbreviate-age (in probe.nu).

use ./probe.nu *

# Top-level entry. Takes the list of probed projects from probe-projects
# and prints the full report to stdout.
export def print-git-report [report: list] {
    let total = ($report | length)
    let by_state = ($report | group-by state)
    let n_ahead = ($by_state | get --optional ahead | default [] | length)
    let n_behind = ($by_state | get --optional behind | default [] | length)
    let n_dirty = ($by_state | get --optional dirty | default [] | length)
    let n_diverged = ($by_state | get --optional diverged | default [] | length)
    let n_dirty_diverged = ($by_state | get --optional 'dirty+diverged' | default [] | length)
    let n_clean = ($by_state | get --optional clean | default [] | length)
    let n_no_remote = ($by_state | get --optional no-remote | default [] | length)
    let n_no_git = ($by_state | get --optional no-git | default [] | length)

    let div_top = (ansi cyan) ++ '════════════════════════════════════════════════════════════════════' ++ (ansi reset)
    let div_section = (ansi dark_gray)

    print ''
    print $div_top
    print $"  (ansi cyan_bold)git status across local projects(ansi reset) — (ansi white_bold)($total)(ansi reset) probed"
    print $div_top
    print $"  (ansi yellow)↑(ansi reset) ahead:           (ansi yellow_bold)($n_ahead)(ansi reset)  (ansi dark_gray)\(unpushed commits\)(ansi reset)"
    print $"  (ansi blue)↓(ansi reset) behind:          (ansi blue_bold)($n_behind)(ansi reset)  (ansi dark_gray)\(remote ahead, needs pull\)(ansi reset)"
    print $"  (ansi red)✦(ansi reset) dirty:           (ansi red_bold)($n_dirty)(ansi reset)  (ansi dark_gray)\(uncommitted changes\)(ansi reset)"
    print $"  (ansi magenta)⤬(ansi reset) diverged:        (ansi magenta_bold)($n_diverged)(ansi reset)  (ansi dark_gray)\(both ahead and behind\)(ansi reset)"
    print $"  (ansi red)✦(ansi reset)(ansi magenta)⤬(ansi reset) dirty+diverged:  (ansi red_bold)($n_dirty_diverged)(ansi reset)"
    print $"  (ansi green)✓(ansi reset) clean:           (ansi green_bold)($n_clean)(ansi reset)"
    print $"  (ansi dark_gray)⊘(ansi reset) no remote:       (ansi dark_gray)($n_no_remote)(ansi reset)  (ansi dark_gray)\(local-only, never pushed\)(ansi reset)"
    print $"  (ansi dark_gray)⊘(ansi reset) no git:          (ansi dark_gray)($n_no_git)(ansi reset)"
    print ''

    # Column widths precomputed from the data — pad each cell exactly to
    # fit the longest value in its column, +1 char of breathing room.
    # Avoids both wasted whitespace on short tables and truncation on
    # wide ones.
    let name_max = ($report | each {|p| $p.name | str length } | math max | default 0)
    let path_max = ($report | each {|p| $p.path | str length } | math max | default 0)
    let branch_max = ($report | each {|p| ($p.branch | default '(detached)') | str length } | math max | default 0)
    let NAME_W = ($name_max + 1)
    let PATH_W = ($path_max + 1)
    let BRANCH_W = ($branch_max + 1)

    # Count cell — fixed 5-char "↑N" / "↓N" / "✦N", colored when nonzero,
    # dim gray with `·` placeholder when zero. Same on/off pattern as the
    # main report's tag matrix.
    let count_cell = {|val, glyph, color|
        let raw = if $val > 0 { $"($glyph)($val)" } else { $"($glyph)·" }
        let pad = ($raw | fill --alignment left --width 5)
        if $val > 0 {
            $"($color)($pad)(ansi reset)"
        } else {
            $"(ansi dark_gray)($pad)(ansi reset)"
        }
    }

    let AGE_W = 5
    let render_row = {|p, mark, mark_color|
        let a = (do $count_cell $p.ahead '↑' (ansi yellow))
        let b = (do $count_cell $p.behind '↓' (ansi blue))
        let d = (do $count_cell $p.dirty '✦' (ansi red))
        let counts = $"($a) ($b) ($d)"
        let mark_pad = ($mark | fill --alignment left --width 3)
        let branch_raw = ($p.branch | default '(detached)')
        let branch_pad = ($branch_raw | fill --alignment left --width $BRANCH_W)
        let branch_color = if (($p.branch | default '') | str length) > 0 {
            (ansi cyan)
        } else {
            (ansi dark_gray)
        }
        let age_raw = (abbreviate-age ($p.age | default ''))
        let age_pad = ($age_raw | fill --alignment left --width $AGE_W)
        let name_pad = ($p.name | fill --alignment left --width $NAME_W)
        let path_pad = ($p.path | fill --alignment left --width $PATH_W)
        # Dim states (no-remote, no-git, clean): name renders dim gray to
        # match the main report's pending aesthetic. Other states keep
        # name bold-white as the focal element.
        let dim_row = ($p.state in ['no-remote', 'no-git', 'clean'])
        let name_color = if $dim_row { (ansi dark_gray) } else { (ansi white_bold) }
        # Column order: short slots on the left (counts, mark, branch, age),
        # then the wide name+path columns. Keeps the most-information-dense
        # bits in the eye's first sweep across each row.
        print $"    ($counts)  ($mark_color)($mark_pad)(ansi reset)  ($branch_color)($branch_pad)(ansi reset)  (ansi dark_gray)($age_pad)(ansi reset)  ($name_color)($name_pad)(ansi reset)  (ansi dark_gray)($path_pad)(ansi reset)"
    }

    let print_group = {|key, header_text, mark, mark_color|
        let entries = ($by_state | get --optional $key | default [] | sort-by name)
        if ($entries | length) > 0 {
            print $"($div_section)── (ansi reset)($mark_color)($header_text)(ansi reset) ($div_section)──────────────────────────────────────────(ansi reset)"
            for p in $entries { do $render_row $p $mark $mark_color }
            print ''
        }
    }

    do $print_group 'dirty+diverged' 'DIRTY + DIVERGED' '✦⤬' (ansi red_bold)
    do $print_group 'diverged'        'DIVERGED'         '⤬'  (ansi magenta_bold)
    do $print_group 'dirty'           'DIRTY'            '✦'  (ansi red_bold)
    do $print_group 'ahead'           'AHEAD'            '↑'  (ansi yellow_bold)
    do $print_group 'behind'          'BEHIND'           '↓'  (ansi blue_bold)
    do $print_group 'no-remote'       'NO REMOTE'        '⊘'  (ansi dark_gray)
    do $print_group 'no-git'          'NO GIT'           '⊘'  (ansi dark_gray)
}
