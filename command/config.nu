# command/config.nu — `monoregen config` thin wirer.
#
# Pretty-prints the parsed orgmap.toml as a nu record. Useful for
# debugging schema misreads, verifying that resolution chains see what
# you expect, and double-checking [sections]/[stages]/[overrides] order.

use ../picture/orgmap.nu *

export def run-config [config: string] {
    load-orgmap $config
}
