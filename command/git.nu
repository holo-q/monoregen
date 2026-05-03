# command/git.nu — `monoregen git` thin wirer.
#
# Pure-local git-state probe + render. No GH fetch, no Picture, no
# manifest — independent side door focused on working-tree status.

use ../picture/orgmap.nu *
use ../git_state/probe.nu *
use ../git_state/render.nu *

export def run-git [config: string] {
    let orgmap = (load-orgmap $config)
    let report = (probe-projects $orgmap)
    print-git-report $report
}
