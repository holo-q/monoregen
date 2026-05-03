# command/preview.nu — `monoregen preview` thin wirer.
#
# Live edit ↔ render loop. Two-phase startup:
#   1. Prime the gh cache with one fresh `monoregen write` (full fetch)
#   2. Spawn watchexec re-running `monoregen write --cached` on every
#      save of orgmap.toml or the monoregen script
#   3. Run gh-markdown-preview server in the foreground, serving the
#      rendered README with browser auto-reload
#
# The watchexec subprocess is backgrounded; bash's `trap` catches Ctrl+C
# and kills it on exit. Done in bash because nu's process management
# (background jobs, signal traps) is less ergonomic for this orchestration
# than a 5-line bash heredoc.
#
# All paths derived from the orgmap config — `[output].readme` is the
# file gh-markdown-preview watches. Repo dir = parent's parent of the
# README target (matches the convention of `<repo>/profile/README.md`).

use ../picture/orgmap.nu *

const PREVIEW_PORT = 6420

export def run-preview [config: string, self: string] {
    let config_abs = ($config | path expand)
    let self_abs = ($self | path expand)
    let orgmap = (load-orgmap $config)
    let readme_abs = ($orgmap.output.readme | path expand)
    # gh-markdown-preview wants a path relative to its serving root, so
    # we cd into the README's enclosing repo and pass the relative path.
    # Convention: <repo>/profile/README.md → repo_dir = parent's parent.
    let readme_dir = ($readme_abs | path dirname)
    let repo_dir = ($readme_dir | path dirname)
    let readme_rel = $"($readme_dir | path basename)/($readme_abs | path basename)"

    print $"priming cache + spawning preview server on http://localhost:($PREVIEW_PORT)"
    print $"  config:  ($config_abs)"
    print $"  README:  ($readme_abs)"
    print ''

    ^bash -c $"
        set -e
        cd '($repo_dir)'
        nu '($self_abs)' write --config '($config_abs)' || exit 1
        watchexec --watch '($config_abs)' --watch '($self_abs)' --no-vcs-ignore --restart --debounce 100 -- nu '($self_abs)' write --config '($config_abs)' --cached &
        WATCHER_PID=\$!
        trap 'kill \$WATCHER_PID 2>/dev/null' EXIT INT TERM
        gh markdown-preview '($readme_rel)' --port ($PREVIEW_PORT) --disable-auto-open
    "
}
