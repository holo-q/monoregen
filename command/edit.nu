# command/edit.nu — `monoregen edit` thin wirer.
#
# Opens the orgmap.toml in $EDITOR (falls back to nvim). Trivial wrapper
# but useful as a CLI shortcut — saves typing the full path when you're
# in autodiscovery mode (when that lands).

export def run-edit [config: string] {
    let target = ($config | path expand)
    if not ($target | path exists) {
        error make { msg: $"orgmap not found at ($target)" }
    }
    let editor = ($env.EDITOR? | default 'nvim')
    ^$editor $target
}
