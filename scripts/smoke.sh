#!/usr/bin/env bash
# Run a built wk once through each subcommand.
#
# --aot can't cross-compile, so every release target is built on its own
# runner, and the Docker e2e suite can't run on the macOS ones. This is the check
# that the binary about to ship starts and answers there.
set -euo pipefail

wk="${1:-dist/wk}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

"$wk" --version
"$wk" init | grep -q '^_wk_widget()'

# `wk run` opens /dev/tty, so script(1) supplies a pty. `--up-one-line false`
# keeps wk from asking the pty for the cursor position, which nothing would
# answer, and `--inputs` names a whole chord, so wk never waits for a key.
command=$(printf '%q ' "$wk" run --config e2e/fixtures/widget.yaml --up-one-line false --inputs 'g p')
command+=$(printf '>%q; printf %%s "$?" >%q' "$work/stdout" "$work/status")
case "$(uname -s)" in
  # macOS's script(1) gives up on a FIFO as stdin ("tcgetattr/ioctl: Operation
  # not supported on socket"). It writes ^D into the pty at EOF only while the
  # pty is in canonical mode, and wk reads no key here anyway.
  Darwin) script -q /dev/null bash -c "$command" </dev/null ;;
  # util-linux's script(1) writes ^D into the pty at EOF, so its stdin is a FIFO
  # held open read-write, which never reaches EOF (as in e2e/helpers/common.bash).
  *)
    mkfifo "$work/stdin"
    SHELL=/bin/bash script -qec "$command" /dev/null <>"$work/stdin"
    ;;
esac >"$work/script.log" 2>&1 || script_status=$?

status="$(cat "$work/status" 2>/dev/null || echo 'none')"
if [[ "$status" != 0 ]]; then
  echo "wk run exited with ${status} (script(1) exited with ${script_status:-0}). script(1) printed:" >&2
  od -c "$work/script.log" >&2
  exit 1
fi
if ! printf '\t\tgit push\n' | cmp -s - "$work/stdout"; then
  echo 'wk run printed an unexpected result:' >&2
  od -c "$work/stdout" >&2
  exit 1
fi
echo 'wk run: ok'
