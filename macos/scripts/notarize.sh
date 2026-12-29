#!/usr/bin/env bash
set -euo pipefail

INPUT_PATH="${1:-}"
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/usagekit-notarize.XXXXXX")"
NOTARY_TIMEOUT="${NOTARY_TIMEOUT:-15m}"

cleanup() {
    rm -rf "$TMP_DIR"
}
trap cleanup EXIT

if [[ -z "$INPUT_PATH" ]]; then
    echo "Usage: $0 <path-to-app|dmg|pkg|zip>"
    exit 1
fi

if [[ ! -e "$INPUT_PATH" ]]; then
    echo "Error: path not found at $INPUT_PATH"
    exit 1
fi

submit_for_notarization() {
    local submit_path="$1"
    local result="$TMP_DIR/submission.json"
    local -a args

    if [[ -n "${NOTARYTOOL_KEYCHAIN_PROFILE:-}" ]]; then
        args=(--keychain-profile "$NOTARYTOOL_KEYCHAIN_PROFILE")
    elif [[ -n "${APPLE_ID:-}" && -n "${APPLE_TEAM_ID:-}" && -n "${APPLE_APP_SPECIFIC_PASSWORD:-}" ]]; then
        args=(
            --apple-id "$APPLE_ID"
            --team-id "$APPLE_TEAM_ID"
            --password "$APPLE_APP_SPECIFIC_PASSWORD"
        )
    elif [[ -n "${NOTARYTOOL_KEY_PATH:-}" && -n "${NOTARYTOOL_KEY_ID:-}" ]]; then
        args=(
            --key "$NOTARYTOOL_KEY_PATH"
            --key-id "$NOTARYTOOL_KEY_ID"
        )
        if [[ -n "${NOTARYTOOL_ISSUER:-}" ]]; then
            args+=(--issuer "$NOTARYTOOL_ISSUER")
        fi
    else
        echo "Error: missing notarization credentials"
        echo "Set NOTARYTOOL_KEYCHAIN_PROFILE, or APPLE_ID/APPLE_TEAM_ID/APPLE_APP_SPECIFIC_PASSWORD,"
        echo "or NOTARYTOOL_KEY_PATH/NOTARYTOOL_KEY_ID with optional NOTARYTOOL_ISSUER."
        exit 1
    fi

    local exit_code=0
    xcrun notarytool submit "$submit_path" --wait --timeout "$NOTARY_TIMEOUT" \
        --output-format json "${args[@]}" > "$result" || exit_code=$?
    cat "$result"
    local status
    status="$(plutil -extract status raw "$result" 2>/dev/null || true)"
    if [[ "$exit_code" -ne 0 || "$status" != "Accepted" ]]; then
        local submission_id
        submission_id="$(plutil -extract id raw "$result" 2>/dev/null || true)"
        if [[ "$status" == "Invalid" && -n "$submission_id" ]]; then
            xcrun notarytool log "$submission_id" "${args[@]}" >&2 || true
        fi
        echo "Error: notarization was not accepted" >&2
        exit 1
    fi
}

staple_and_validate() {
    local path="$1"

    xcrun stapler staple -v "$path"
    xcrun stapler validate -v "$path"
}

case "$INPUT_PATH" in
    *.app)
        APP_NAME="$(basename "$INPUT_PATH")"
        SUBMISSION_ZIP="$TMP_DIR/${APP_NAME%.app}.zip"

        echo "==> Creating notarization archive for $(basename "$INPUT_PATH")..."
        ditto -c -k --sequesterRsrc --keepParent "$INPUT_PATH" "$SUBMISSION_ZIP"

        echo "==> Submitting app archive for notarization..."
        submit_for_notarization "$SUBMISSION_ZIP"

        echo "==> Stapling app bundle..."
        staple_and_validate "$INPUT_PATH"
        ;;
    *.dmg|*.pkg|*.zip)
        echo "==> Submitting $(basename "$INPUT_PATH") for notarization..."
        submit_for_notarization "$INPUT_PATH"

        if [[ "$INPUT_PATH" != *.zip ]]; then
            echo "==> Stapling notarization ticket..."
            staple_and_validate "$INPUT_PATH"
        fi
        ;;
    *)
        echo "Error: unsupported notarization input '$INPUT_PATH'"
        exit 1
        ;;
esac

echo "==> Notarization completed for $(basename "$INPUT_PATH")"
