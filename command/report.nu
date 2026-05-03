# command/report.nu — `monoregen report` thin wirer.
#
# Builds the Picture, loads the prior manifest snapshot, computes the
# diff, and prints the diagnostic terminal report. No file I/O beyond
# the manifest read.

use ../picture/orgmap.nu *
use ../picture/build.nu *
use ../emit/manifest.nu *
use ../emit/report.nu *

export def run-report [config: string, --cached] {
    let orgmap = (load-orgmap $config)
    let picture = if $cached {
        build-picture $orgmap --cached
    } else {
        build-picture $orgmap
    }
    let manifest = (load-manifest $orgmap.output.manifest)
    let rendered = ($picture.projects | where status == 'rendered')
    let diff = (diff-against-manifest $rendered $manifest)
    print-report $picture $diff
}
