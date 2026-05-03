# command/sync.nu — `monoregen sync` thin wirer.
#
# Inscribes every upstream project into the [sections] block of
# orgmap.toml. Builds the Picture (cached when possible — sync doesn't
# need fresh GH state, just whatever's already known), then writes the
# new block back to the config file via emit/sync.nu.

use ../picture/orgmap.nu *
use ../picture/build.nu *
use ../emit/sync.nu *

export def run-sync [config: string, --cached] {
    let orgmap = (load-orgmap $config)
    let picture = if $cached {
        build-picture $orgmap --cached
    } else {
        build-picture $orgmap
    }
    write-sync $picture $config
}
