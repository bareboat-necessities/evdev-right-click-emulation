check_debian_target() {
    case "${DEBIAN_SUITE:?Debian suite is required}" in
        bookworm) suite_revision=deb12u1 ;;
        trixie) suite_revision=deb13u1 ;;
        *) printf 'Unsupported Debian suite: %s\n' "$DEBIAN_SUITE" >&2; return 1 ;;
    esac
    case "${DEBIAN_ARCHITECTURE:?Debian architecture is required}" in
        amd64|arm64|armhf) ;;
        *) printf 'Unsupported Debian architecture: %s\n' "$DEBIAN_ARCHITECTURE" >&2; return 1 ;;
    esac
    actual_suite=$(. /etc/os-release; printf '%s:%s' "$ID" "${VERSION_CODENAME:-}")
    actual_arch=$(dpkg --print-architecture)
    if [[ "$actual_suite" != "debian:$DEBIAN_SUITE" || "$actual_arch" != "$DEBIAN_ARCHITECTURE" ]]; then
        printf 'Expected Debian %s/%s, got %s/%s\n' \
            "$DEBIAN_SUITE" "$DEBIAN_ARCHITECTURE" "$actual_suite" "$actual_arch" >&2
        return 1
    fi
}
