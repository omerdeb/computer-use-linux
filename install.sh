#!/usr/bin/env bash
# Computer Use Linux installer — creates CLI/MCP/HTTP wrappers and checks dependencies.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="${CUL_BIN:-$HOME/bin}"
DRY_RUN=0

usage() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Install Computer Use Linux wrapper scripts into \$CUL_BIN (default: \$HOME/bin)
and check runtime dependencies.

Options:
  --dry-run   Print planned wrapper paths without writing any files
  -h, --help  Show this help message and exit
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --dry-run) DRY_RUN=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "error: unknown option: $1" >&2; exit 1 ;;
    esac
done

echo "Computer Use Linux installer"
echo "  project : $ROOT"
echo "  bin     : $BIN"
echo

if [[ $DRY_RUN -eq 1 ]]; then
    echo "Dry run — planned wrapper paths (no files written):"
    echo "  $BIN/computer-use-linux"
    if [[ ! -e "$BIN/cul" ]] && ! command -v cul >/dev/null 2>&1; then
        echo "  $BIN/cul -> computer-use-linux"
    fi
    echo "  $BIN/computer-use-linux-agent"
    echo "  $BIN/computer-use-linux-http"
    echo "  $BIN/computer-use-linux-mcp"
    exit 0
fi

mkdir -p "$BIN"

# --- wrapper: computer-use-linux (CLI) ---
cat > "$BIN/computer-use-linux" <<EOF
#!/bin/bash
export PYTHONPATH="$ROOT/core:$ROOT/adapters/cli:\$PYTHONPATH"
exec python3 "$ROOT/adapters/cli/computer_use_linux_cli.py" "\$@"
EOF
chmod +x "$BIN/computer-use-linux"
# short alias (fewer tokens in agent commands); do not overwrite an existing 'cul'
if [[ ! -e "$BIN/cul" ]] && ! command -v cul >/dev/null 2>&1; then
    ln -s computer-use-linux "$BIN/cul"
fi

# --- wrapper: computer-use-linux-agent (text protocol) ---
cat > "$BIN/computer-use-linux-agent" <<EOF
#!/bin/bash
export PYTHONPATH="$ROOT/core:$ROOT/adapters/cli:\$PYTHONPATH"
exec python3 "$ROOT/adapters/cli/agent_loop.py" "\$@"
EOF
chmod +x "$BIN/computer-use-linux-agent"

# --- wrapper: computer-use-linux-http ---
cat > "$BIN/computer-use-linux-http" <<EOF
#!/bin/bash
export PYTHONPATH="$ROOT/core:\$PYTHONPATH"
exec python3 "$ROOT/adapters/http/server.py" "\$@"
EOF
chmod +x "$BIN/computer-use-linux-http"

# --- wrapper: computer-use-linux-mcp ---
cat > "$BIN/computer-use-linux-mcp" <<EOF
#!/bin/bash
export PYTHONPATH="$ROOT/core:$ROOT/adapters/mcp:\$PYTHONPATH"
exec python3 "$ROOT/adapters/mcp/server.py" "\$@"
EOF
chmod +x "$BIN/computer-use-linux-mcp"

echo "✓ wrappers installed: computer-use-linux, computer-use-linux-agent, computer-use-linux-http, computer-use-linux-mcp"
echo

# --- dependency check ---
chk() { if command -v "$1" >/dev/null 2>&1; then echo "  ✓ $1"; else echo "  ✗ $1 — $2"; fi; }
pychk() { if python3 -c "$1" >/dev/null 2>&1; then echo "  ✓ $2"; else echo "  ✗ $2 — $3"; fi; }
echo "Dependencies (details: docs/DEPENDENCIES.md):"
pychk "import dbus; import gi; gi.require_version('Gio','2.0')" "D-Bus (python3-dbus, python3-gi)" "sudo apt install python3-dbus python3-gi"
pychk "import gi; gi.require_version('Atspi','2.0'); from gi.repository import Atspi" "AT-SPI element tree" "sudo apt install gir1.2-atspi-2.0"
busctl --user get-property org.freedesktop.portal.Desktop /org/freedesktop/portal/desktop \
    org.freedesktop.portal.RemoteDesktop version >/dev/null 2>&1 \
    && echo "  ✓ RemoteDesktop portal (mouse+keyboard)" \
    || echo "  ✗ RemoteDesktop portal — sudo apt install xdg-desktop-portal-kde pipewire"
pychk "import gi; gi.require_version('Gst','1.0'); from gi.repository import Gst; Gst.init(None); assert Gst.ElementFactory.find('pipewiresrc')" \
    "fast screenshot (GStreamer pipewiresrc, ~0.1s)" "sudo apt install gstreamer1.0-pipewire (fallback: portal ~1.5s)"
chk wl-copy   "for Unicode/emoji typing: sudo apt install wl-clipboard"
chk tmux      "for terminal sessions: sudo apt install tmux (fallback: PTY)"
command -v spectacle >/dev/null 2>&1 || command -v grim >/dev/null 2>&1 \
    && echo "  ✓ screenshot (spectacle/grim)" \
    || echo "  ✗ screenshot — sudo apt install spectacle"
pychk "import PIL" "Pillow (crop/resize)" "sudo apt install python3-pil"
pychk "import Xlib" "python-xlib (visible agent cursor)" "sudo apt install python3-xlib"
pychk "import mcp" "mcp (MCP adapter, optional)" "pip install 'mcp>=2'"

echo
if [[ ":$PATH:" != *":$BIN:"* ]]; then
  echo "⚠  $BIN is not in PATH. Add it to your shell profile:"
  echo "     export PATH=\"$BIN:\$PATH\""
fi
echo "Next step:         computer-use-linux setup   (KDE asks for 'Remote control' permission once)"
echo "MCP (Claude Code): claude mcp add computer-use-linux -- $BIN/computer-use-linux-mcp"
