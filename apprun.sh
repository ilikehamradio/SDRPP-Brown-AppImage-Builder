#!/bin/bash
# AppImage entry: point SDR++ Brown at bundled share/ and plugin dirs (not /usr/...).
# Many runtimes set argv0 to the .AppImage path, not AppRun — do not use $0 alone for HERE.
HERE=""
if [ -n "${APPDIR:-}" ] && [ -d "$APPDIR/usr/share/sdrpp" ]; then
    HERE="$APPDIR"
elif [ -n "${BASH_SOURCE[0]:-}" ]; then
    _ap="$(readlink -f "${BASH_SOURCE[0]}")"
    _root="$(dirname "$_ap")"
    if [ -d "$_root/usr/share/sdrpp" ]; then
        HERE="$_root"
    fi
fi
if [ -z "$HERE" ]; then
    _x0="$(readlink -f "$0" 2>/dev/null || printf '%s' "$0")"
    _d0="$(dirname "$_x0")"
    if [ -d "$_d0/usr/share/sdrpp" ]; then
        HERE="$_d0"
    fi
fi
if [ -z "$HERE" ]; then
    echo "[SDR++ Brown] Could not find AppDir (bundled usr/share/sdrpp). APPDIR=${APPDIR:-} argv0=$0" >&2
    exit 1
fi

export LD_LIBRARY_PATH="$HERE/usr/lib:$HERE/usr/lib/x86_64-linux-gnu:$HERE/usr/lib64:${LD_LIBRARY_PATH:-}"
export QT_PLUGIN_PATH="$HERE/usr/plugins"
export QML2_IMPORT_PATH="$HERE/usr/qml"

SOAPY_SDR_PLUGIN_PATH="$(ls -d "$HERE"/usr/lib/x86_64-linux-gnu/SoapySDR/modules* 2>/dev/null | head -1)"
export SOAPY_SDR_PLUGIN_PATH

UHD_BASE="$(ls -d "$HERE"/usr/lib/x86_64-linux-gnu/uhd "$HERE"/usr/lib/uhd 2>/dev/null | head -1)"
export UHD_MODULE_PATH="${UHD_BASE:+$UHD_BASE/modules}"

RES="$HERE/usr/share/sdrpp"
if [ -d "$HERE/usr/lib/x86_64-linux-gnu/sdrpp/plugins" ]; then
    MOD="$HERE/usr/lib/x86_64-linux-gnu/sdrpp/plugins"
else
    MOD="$HERE/usr/lib/sdrpp/plugins"
fi

if [ ! -d "$RES" ]; then
    echo "[SDR++ Brown] Missing resource tree: $RES" >&2
    exit 1
fi
if [ ! -d "$MOD" ]; then
    echo "[SDR++ Brown] Missing plugin dir: $MOD" >&2
    exit 1
fi

CFG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/sdrpp-brown"
CFG="$CFG_DIR/config.json"
mkdir -p "$CFG_DIR"

patch_cfg() {
    export CFG RES MOD
    if command -v python3 >/dev/null 2>&1; then
        python3 -c '
import json, os
cfg, res, mod = os.environ["CFG"], os.environ["RES"], os.environ["MOD"]
d = {}
if os.path.isfile(cfg):
    try:
        with open(cfg) as f:
            d = json.load(f)
    except Exception:
        pass
d["resourcesDirectory"] = res
d["modulesDirectory"] = mod
with open(cfg, "w") as f:
    json.dump(d, f, indent=4)
    f.flush()
    os.fsync(f.fileno())
'
        return 0
    fi
    if command -v jq >/dev/null 2>&1; then
        if [ -f "$CFG" ]; then
            jq --arg r "$RES" --arg m "$MOD" '.resourcesDirectory = $r | .modulesDirectory = $m' "$CFG" >"$CFG.tmp"
            mv "$CFG.tmp" "$CFG"
        else
            jq -n --arg r "$RES" --arg m "$MOD" '{resourcesDirectory: $r, modulesDirectory: $m}' >"$CFG"
        fi
        return 0
    fi
    echo "[SDR++ Brown AppImage] Install python3 or jq to merge bundled paths into $CFG" >&2
    return 1
}

if ! patch_cfg; then
    if [ ! -f "$CFG" ]; then
        printf '{"resourcesDirectory":"%s","modulesDirectory":"%s"}\n' "$RES" "$MOD" >"$CFG"
    else
        echo "[SDR++ Brown AppImage] Install python3 or jq, or edit $CFG and set:" >&2
        echo "  resourcesDirectory -> $RES" >&2
        echo "  modulesDirectory   -> $MOD" >&2
        exit 1
    fi
fi

# Optional: gtk2 platform theme on GNOME/XFCE (linuxdeploy-plugin-qt)
if [ -f "$HERE/apprun-hooks/linuxdeploy-plugin-qt-hook.sh" ]; then
    # shellcheck source=/dev/null
    . "$HERE/apprun-hooks/linuxdeploy-plugin-qt-hook.sh"
fi

exec "$HERE/usr/bin/sdrpp" "$@"
