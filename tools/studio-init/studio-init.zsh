# Source this file from your zsh startup configuration.
studio-init() {
    local installer="${${(%):-%x}:A:h}/install.py"
    STUDIO_TEMPLATE="${STUDIO_TEMPLATE:-}" command python3 "$installer" "$@"
}
