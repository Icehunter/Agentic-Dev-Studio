# Read the resolved bevy crate versions from Cargo's generated lockfile.
# One version per line, in file order. No Cargo invocation or network access.
function emit() {
    if (package && name == "bevy" && version ~ /^[0-9]+\.[0-9]+\.[0-9]+([+-][a-zA-Z0-9.+-]+)?$/ && !seen[version]++) {
        print version
    }
}

/^[[:space:]]*\[/ {
    emit()
    package = ($0 ~ /^[[:space:]]*\[\[package\]\][[:space:]]*$/)
    name = version = ""
    next
}

package && /^[[:space:]]*(name|version)[[:space:]]*=[[:space:]]*"[^"]*"[[:space:]]*$/ {
    value = $0
    sub(/^[^"]*"/, "", value)
    sub(/"[[:space:]]*$/, "", value)
    if ($0 ~ /^[[:space:]]*name/) name = value
    else version = value
}

END { emit() }
