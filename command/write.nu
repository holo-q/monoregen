# command/write.nu — `monoregen write` thin wirer.
#
# Builds the Picture and fans out to every emitter that produces a
# user-facing artifact: marketplace.json, README projects section, and
# manifest snapshot (the diff baseline for subsequent reports).
#
# `--cached` skips the gh fetch and reads from the on-disk cache —
# turns re-renders from ~3-5s into ~250ms. The watcher path uses this.

use ../picture/orgmap.nu *
use ../picture/build.nu *
use ../emit/readme.nu *
use ../emit/marketplace.nu *
use ../emit/manifest.nu *

export def run-write [config: string, --cached] {
    let orgmap = (load-orgmap $config)
    let picture = if $cached {
        build-picture $orgmap --cached
    } else {
        build-picture $orgmap
    }

    # plugin_marketplace feature flag — defaults true for backward compat.
    # Turn off in [features] when an org doesn't ship Claude Code plugins.
    let plugin_marketplace = ($orgmap.features? | default {} | get --optional plugin_marketplace | default true)
    if $plugin_marketplace {
        write-marketplace $picture
    }

    write-readme $picture

    let rendered = ($picture.projects | where status == 'rendered')
    write-manifest $orgmap.output.manifest $rendered
    print ''
    print '  next: review the diff in your README target repo, then commit + push'
}
