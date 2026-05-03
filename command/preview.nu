# command/preview.nu — `monoregen preview` thin wirer.
#
# Live edit ↔ render loop with cross-restart browser persistence.
#
#   1. Prime the gh cache with one fresh `monoregen write` (full fetch)
#   2. Spawn the gh-markdown-preview server DETACHED — it survives
#      Ctrl+C of this command. Browser's WebSocket stays connected
#      across `just preview` restarts, so reloads fire automatically
#      whenever the README is rewritten (no manual page refresh needed).
#   3. Run watchexec in the foreground, re-running
#      `monoregen write --cached` on every save of orgmap.toml or the
#      monoregen script. Ctrl+C kills only watchexec.
#
# Preview server PID is tracked in /tmp/monoregen-preview.pid so a
# subsequent `monoregen preview` invocation reuses the running server
# instead of fighting it on the port. To stop the preview server
# explicitly: `pkill -f 'gh markdown-preview'` (or use the printed PID).
#
# Done in bash because nu's process management (nohup, signal traps,
# detached subprocesses) is less ergonomic for this orchestration.
#
# All paths derived from the orgmap config — `[output].readme` is the
# file gh-markdown-preview watches. Repo dir = parent's parent of the
# README target (matches the convention of `<repo>/profile/README.md`).

use ../picture/orgmap.nu *

const PREVIEW_PORT = 6420
const PREVIEW_PIDFILE = '/tmp/monoregen-preview.pid'
const PREVIEW_LOGFILE = '/tmp/monoregen-preview.log'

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

    print $"  config:  ($config_abs)"
    print $"  README:  ($readme_abs)"
    print ''

    # Pass values to bash via env vars rather than string interpolation —
    # nu's $"..." parser chokes on nested quote escapes when the bash
    # script grows past trivial.
    let envvars = {
        MR_REPO_DIR: $repo_dir
        MR_README_REL: $readme_rel
        MR_CONFIG: $config_abs
        MR_SELF: $self_abs
        MR_PIDFILE: $PREVIEW_PIDFILE
        MR_LOGFILE: $PREVIEW_LOGFILE
        MR_PORT: ($PREVIEW_PORT | into string)
    }

    with-env $envvars {
        ^bash -c '
            set -e

            # Reuse existing preview server if one is already running on
            # this port — keeps the browser WebSocket alive across
            # monoregen restarts, so re-running just preview does not
            # require a manual page reload to see the latest README.
            if [ -f "$MR_PIDFILE" ] && kill -0 $(cat "$MR_PIDFILE") 2>/dev/null; then
                echo "  preview server already running on http://localhost:$MR_PORT (pid=$(cat $MR_PIDFILE))"
                echo "  reusing — browser WebSocket stays connected across restart"
            else
                rm -f "$MR_PIDFILE"
                cd "$MR_REPO_DIR"
                nu "$MR_SELF" write --config "$MR_CONFIG" || exit 1
                nohup gh markdown-preview "$MR_README_REL" --port "$MR_PORT" --disable-auto-open > "$MR_LOGFILE" 2>&1 &
                echo $! > "$MR_PIDFILE"
                echo "  spawned preview server pid=$(cat $MR_PIDFILE) → http://localhost:$MR_PORT"
                sleep 0.3
            fi
            echo ""

            # Watchexec foreground; only it dies on Ctrl+C. The detached
            # gh-markdown-preview survives, keeping the browser tab alive.
            cd "$MR_REPO_DIR"
            trap "echo; echo \"  preview server still running on http://localhost:$MR_PORT (pkill -f gh markdown-preview to stop)\"" EXIT INT TERM
            watchexec --watch "$MR_CONFIG" --watch "$MR_SELF" --no-vcs-ignore --restart --debounce 100 -- nu "$MR_SELF" write --config "$MR_CONFIG" --cached
        '
    }
}
