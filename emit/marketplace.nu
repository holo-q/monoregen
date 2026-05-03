# emit/marketplace.nu — Claude Code plugin marketplace.json emitter.
#
# Single emitter, single output: a marketplace.json that aggregates every
# .claude-plugin/plugin.json in the org under one schema-conformant doc.
# Both Claude Code's marketplace loader and Codex's plugin host accept
# this shape (Codex via `source: 'url'` entries — see picture/gh.nu's
# to-plugin-entry for the rationale).
#
# Pure consumer of Picture — reads `.plugins`, `.scan_meta.gh_org`, and
# `.orgmap.output.marketplace` (the destination path). No internal deps.

# Build the marketplace document record. Pure transform — no I/O. Takes
# the org name + the list of plugin entries (already-shaped by
# picture/gh.nu's to-plugin-entry). Returned record matches the schema
# at https://anthropic.com/claude-code/marketplace.schema.json.
export def build-marketplace [org: string, plugins: list] {
    {
        '$schema': 'https://anthropic.com/claude-code/marketplace.schema.json'
        name: $org
        description: $"($org)'s Claude Code plugins — auto-generated from .claude-plugin/plugin.json across the org"
        owner: { name: $org url: $"https://github.com/($org)" }
        plugins: $plugins
    }
}

# Build + write the marketplace.json file from a Picture record. Path
# comes from `picture.orgmap.output.marketplace`; parent dirs are created
# as needed. Idempotent — overwrites the file each time.
export def write-marketplace [picture: record] {
    let path = ($picture.orgmap.output.marketplace | path expand)
    let parent = ($path | path dirname)
    if not ($parent | path exists) { mkdir $parent }
    let doc = (build-marketplace $picture.scan_meta.gh_org $picture.plugins)
    $doc | to json --indent 2 | save --force $path
    print $"  wrote ($path)"
}
