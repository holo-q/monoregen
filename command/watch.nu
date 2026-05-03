# command/watch.nu — `monoregen watch` thin wirer.
#
# Regen-only watcher: spawn watchexec on the orgmap config + the
# monoregen entry script, re-running `monoregen write --cached` on every
# save. No browser preview server — just the regen loop. Useful when
# you want artifacts kept in sync with the config but you're previewing
# the README via your own toolchain.
#
# `--restart` cancels in-flight gens on rapid saves; `--debounce 100`
# sub-human-reaction smooth-out. Both proven against editor double-saves.

export def run-watch [config: string, self: string] {
    let config_abs = ($config | path expand)
    let self_abs = ($self | path expand)
    print $"watching ($config_abs) + ($self_abs)..."
    print '  re-runs `monoregen write --cached` on every save'
    print ''
    ^watchexec --watch $config_abs --watch $self_abs --no-vcs-ignore --restart --debounce 100 -- nu $self_abs write --config $config_abs --cached
}
