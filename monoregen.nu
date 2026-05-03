#!/usr/bin/env nu
# monoregen.nu — entry point. Dispatches to one of eight subcommands.
#
# Architecture (see README.md for the full picture):
#
#   monoregen.nu              — this file: subcommand router only
#
#   picture/                  — TIER 3: build the canonical record
#     orgmap.nu, gh.nu, scan.nu, resolve.nu, build.nu
#
#   emit/                     — TIER 2: each consumes Picture, emits one
#                                       artifact (readme/marketplace/
#                                       report/sync/manifest)
#
#   git_state/                — SIDE DOOR: independent pipeline+render
#                                          for `monoregen git`
#
#   command/                  — TIER 1: thin wirers, one per subcommand
#
# `path self` (parse-time const) gives us our absolute path so subcommands
# that spawn watchexec or other monoregen invocations can pass it through.

use command/write.nu *
use command/report.nu *
use command/sync.nu *
use command/git.nu *
use command/preview.nu *
use command/watch.nu *
use command/edit.nu *
use command/config.nu *

# Captured at parse-time so preview/watch can pass it to watchexec.
const SELF = path self

# No-args invocation prints help. Each subcommand below is a separate
# `def "main <verb>"` — nu's native subcommand dispatch picks the right
# one from argv[1].
def main [] {
    print 'monoregen — monorepo index regenerator'
    print ''
    print 'usage: nu monoregen.nu <subcommand> [options]'
    print ''
    print 'subcommands:'
    print '  write    --config <path> [--cached]    write artifacts (README + marketplace + manifest)'
    print '  report   --config <path> [--cached]    diagnostic terminal report'
    print '  sync     --config <path> [--cached]    rewrite [sections] block in orgmap.toml'
    print '  git      --config <path>               per-repo git-state probe + report'
    print '  preview  --config <path>               live regen + gh-markdown-preview server'
    print '  watch    --config <path>               regen-only watcher (no preview server)'
    print '  edit     --config <path>               $EDITOR on the config file'
    print '  config   --config <path>               pretty-print parsed config'
    print ''
    print 'see README.md for the config schema.'
}

def "main write" [--config: string, --cached] {
    if ($config | is-empty) { error make { msg: 'monoregen write requires --config <path>' } }
    if $cached { run-write $config --cached } else { run-write $config }
}

def "main report" [--config: string, --cached] {
    if ($config | is-empty) { error make { msg: 'monoregen report requires --config <path>' } }
    if $cached { run-report $config --cached } else { run-report $config }
}

def "main sync" [--config: string, --cached] {
    if ($config | is-empty) { error make { msg: 'monoregen sync requires --config <path>' } }
    if $cached { run-sync $config --cached } else { run-sync $config }
}

def "main git" [--config: string] {
    if ($config | is-empty) { error make { msg: 'monoregen git requires --config <path>' } }
    run-git $config
}

def "main preview" [--config: string] {
    if ($config | is-empty) { error make { msg: 'monoregen preview requires --config <path>' } }
    run-preview $config $SELF
}

def "main watch" [--config: string] {
    if ($config | is-empty) { error make { msg: 'monoregen watch requires --config <path>' } }
    run-watch $config $SELF
}

def "main edit" [--config: string] {
    if ($config | is-empty) { error make { msg: 'monoregen edit requires --config <path>' } }
    run-edit $config
}

def "main config" [--config: string] {
    if ($config | is-empty) { error make { msg: 'monoregen config requires --config <path>' } }
    run-config $config
}
