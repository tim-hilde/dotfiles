#!/usr/bin/env zsh
# Run: zsh tests/toggle-sleep.test.zsh

script=${0:A:h}/../raycast/scripts/toggle-sleep.sh

tmp=${$(mktemp -d):A}
trap 'rm -rf $tmp' EXIT

fails=0
assert_eq() {
  [[ $1 == "$2" ]] || { print -r -- "FAIL: $3: expected [$2], got [$1]"; (( fails++ )) }
}

mkdir -p $tmp/bin
cat > $tmp/bin/pmset <<'EOF'
#!/bin/sh
[ "$1" = "-g" ] && printf '%s\n' "$FAKE_PMSET_OUT"
EOF
cat > $tmp/bin/sudo <<'EOF'
#!/bin/sh
echo "$@" >> "$SUDO_LOG"
if [ "${FAKE_SUDO_EXIT:-0}" != 0 ]; then
  echo "sudo: a password is required" >&2
  exit "$FAKE_SUDO_EXIT"
fi
EOF
chmod +x $tmp/bin/*

pmset_out() {
  print -r -- "System-wide power settings:"
  [[ -n $1 ]] && print -r -- " SleepDisabled		$1"
  print -r -- "Currently in use:
 standby              1
 sleep                1 (sleep prevented by powerd, caffeinate)
 displaysleep         10"
}

run_case() {
  local name=$1 state=$2 sudo_exit=$3 want_sudo=$4 want_last=$5 want_code=$6
  : > $tmp/sudo.log
  local out code
  out=$(PATH=$tmp/bin:$PATH SUDO_LOG=$tmp/sudo.log FAKE_SUDO_EXIT=$sudo_exit \
    FAKE_PMSET_OUT="$(pmset_out $state)" "$script" 2>&1)
  code=$?
  local -a lines=("${(@f)out}")
  assert_eq "$(<$tmp/sudo.log)" "$want_sudo" "$name: sudo call"
  assert_eq "$lines[-1]" "$want_last" "$name: last line"
  assert_eq $code $want_code "$name: exit code"
}

run_case "sleep disabled" 1 0 "-n /usr/bin/pmset -a disablesleep 0" "💤 Ruhezustand wieder an" 0
run_case "sleep enabled" 0 0 "-n /usr/bin/pmset -a disablesleep 1" "☕ Ruhezustand aus: Mac bleibt wach" 0
run_case "no SleepDisabled line" "" 0 "-n /usr/bin/pmset -a disablesleep 1" "☕ Ruhezustand aus: Mac bleibt wach" 0
run_case "sudoers entry missing" 0 1 "-n /usr/bin/pmset -a disablesleep 1" "sudoers-Eintrag fehlt: /etc/sudoers.d/pmset" 1

(( fails )) && { print "$fails failure(s)"; exit 1 }
print "all passed"
