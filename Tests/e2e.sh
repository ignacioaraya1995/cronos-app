#!/bin/bash
# Exercise a real installed helper in a fresh home without calling any providers.
# The bash that ships with macOS ignores a failed [[ ]] under set -e, so each one exits by itself.
set -euo pipefail
cd "$(dirname "$0")/.."
cli="${1:-$PWD/.build/portable/Cronos.app/Contents/MacOS/cronos-cli}"
test -x "$cli"
tmp=$(mktemp -d)
export HOME="$tmp/clean user"
mkdir -p "$HOME/bin"
export PATH="$HOME/bin:/usr/bin:/bin"
cat > "$HOME/bin/claude" <<'SH'
#!/bin/bash
set -eu
[[ "$CLAUDE_CONFIG_DIR" == "$HOME/Library/Application Support/Cronos/Profiles/claude/work" || "$CLAUDE_CONFIG_DIR" == "$HOME/existing" ]] || exit 1
[[ -z "${ANTHROPIC_API_KEY:-}" && -z "${CODEX_HOME:-}" ]] || exit 1
if [[ "$*" == 'auth status' ]]; then
  [[ -f "$HOME/login-ok" ]] || { echo '{"loggedIn":false}'; exit 1; }
  echo '{"loggedIn":true,"email":"demo@example.com"}'; exit 0
fi
[[ "$*" == 'auth login' ]] || exit 1
if [[ -f "$HOME/hang" ]]; then echo $$ > "$HOME/login-pid"; exec sleep 60; fi
touch "$HOME/login-ok"
SH
cat > "$HOME/bin/codex" <<'SH'
#!/bin/bash
set -eu
[[ "$CODEX_HOME" == "$HOME/Library/Application Support/Cronos/Profiles/codex/home" ]] || exit 1
[[ -z "${OPENAI_API_KEY:-}" && -z "${CLAUDE_CONFIG_DIR:-}" ]] || exit 1
if [[ "$*" == "login status" ]]; then [[ -f "$HOME/login-codex" ]]; exit; fi
if [[ "$*" == "login" ]]; then touch "$HOME/login-codex"; exit 0; fi
[[ "$*" == "app-server" ]] || exit 1
read -r hello; [[ "$hello" == *initialize* ]] || exit 1
echo '{"id":1,"result":{}}'
read -r ready; [[ "$ready" == *initialized* ]] || exit 1
read -r req; [[ "$req" == *account/rateLimits/read* ]] || exit 1
echo '{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":25,"windowDurationMins":300},"secondary":{"usedPercent":40,"windowDurationMins":10080}}}}'
SH
cat > "$HOME/bin/gcloud" <<'SH'
#!/bin/bash
touch "$HOME/cloud-contacted"
echo '[{"name":"demo","zone":"zone-a","status":"RUNNING"}]'
SH
chmod +x "$HOME"/bin/*
export OPENAI_API_KEY=fixture ANTHROPIC_API_KEY=fixture
"$cli" data | grep -q '"rows":\[\]'
"$cli" add claude work
"$cli" refresh
"$cli" data | grep -q '"signed_in":false'
touch "$HOME/hang"
"$cli" login claude work </dev/null & pid=$!
for _ in {1..50}; do [[ -s "$HOME/login-pid" ]] && break; sleep 0.1; done
kill -TERM $pid
if wait $pid; then exit 1; fi
if kill -0 "$(cat "$HOME/login-pid")" 2>/dev/null; then exit 1; fi
rm "$HOME/hang"
"$cli" login claude work </dev/null
printf "%s" "{\"rate_limits\":{\"seven_day\":{\"used_percentage\":5}}}" | "$cli" capture claude work >/dev/null
"$cli" data | grep -q "\"left\":95"
"$cli" login claude work </dev/null
if "$cli" data | grep -q "\"left\":95"; then exit 1; fi
"$cli" data | grep '"signed_in":true' | grep -q 'demo@example.com'
rm -r "$HOME/Library/Application Support/Cronos/Profiles/claude/work" "$HOME/login-ok"
echo 'PASS: sign-in, cancel, saved account'
mkdir "$HOME/existing" && echo keep > "$HOME/existing/settings.json"
# Usage newer than the sign-in check proves a login.
echo '{"fetched_at":'"$(($(date +%s)+60))"',"windows":{"weekly":{"used":12}}}' > "$HOME/usage.json"
if "$cli" link claude linked "$HOME/missing"; then exit 1; fi
"$cli" link claude linked "$HOME/existing" --launch claude-demo --usage "$HOME/usage.json"
result=$("$cli" data)
[[ "$result" == *'"command":"claude-demo"'* && "$result" == *'"left":88'* ]] || exit 1
[[ $(cat "$HOME/existing/settings.json") == keep && $(ls -A "$HOME/existing") == settings.json ]] || exit 1
[[ "$result" == *'"signed_in":true'* ]] || exit 1
"$cli" login claude linked </dev/null
sed -i '' 's/"fetched_at":[0-9]*/"fetched_at":1000/' "$HOME/usage.json"
[[ $("$cli" data) != *'"left":88'* ]] || exit 1
rm -r "$HOME/Library/Application Support/Cronos/Profiles/claude/linked"
echo 'PASS: link an existing profile without changing it'
"$cli" add claude next
real=$(cat "$HOME/bin/claude")
cat > "$HOME/bin/claude" <<'SH'
#!/bin/bash
if [[ "$1" == auth ]]; then echo '{"loggedIn":true}'; exit 0; fi
printf '%s|' "$CLAUDE_CONFIG_DIR" "$(pwd -P)" "$@" > "$HOME/resumed"
SH
printf '#!/bin/bash\nexport CLAUDE_CONFIG_DIR="$HOME/existing"\nexec claude --own-option "$@"\n' > "$HOME/bin/claude-demo"
chmod +x "$HOME/bin/claude-demo"
"$cli" link claude old "$HOME/existing" --launch claude-demo
mkdir "$HOME/my project" "$HOME/other"
folder=$(cd "$HOME/my project" && pwd -P)
chats="$HOME/existing/projects/$(printf %s "$folder" | tr -c 'A-Za-z0-9' '-')"
mkdir -p "$chats"
chat() { printf '{"type":"assistant","entrypoint":"%s"}\n{"type":"ai-title","aiTitle":"%s"}\n' "$2" "$3" > "$chats/$1.jsonl"; touch -t "$4" "$chats/$1.jsonl"; }
good=11111111-1111-4111-8111-111111111111
chat $good cli 'Fix the \u001b[31mlogin' 202601021200
chat 22222222-2222-4222-8222-222222222222 cli 'Older chat' 202601011200
chat 33333333-3333-4333-8333-333333333333 sdk-cli 'A script' 202601021300
echo '{"type":"mode"}' > "$chats/44444444-4444-4444-8444-444444444444.jsonl"
echo '{"type":"assistant"}' > "$chats/agent-1.jsonl"
before=$(find "$HOME/existing" -type f -exec shasum {} +)
target="$HOME/Library/Application Support/Cronos/Profiles/claude/next"
kept=$(ls -A "$target")
said=$(cd "$HOME/my project" && "$cli" continue claude next </dev/null)
[[ $(cat "$HOME/resumed") == "$target|$folder|--resume|$chats/$good.jsonl|" ]] || exit 1
[[ "$said" == *'"Fix the [31mlogin" (Jan 2, 12:00) from old in next'* && "$said" != *$'\033'* ]] || exit 1
(cd "$HOME/my project" && "$cli" continue claude old </dev/null)
[[ $(cat "$HOME/resumed") == "$HOME/existing|$folder|--own-option|--resume|$chats/$good.jsonl|" ]] || exit 1
[[ $(find "$HOME/existing" -type f -exec shasum {} +) == "$before" && $(ls -A "$target") == "$kept" ]] || exit 1
rm "$HOME/resumed"
if (cd "$HOME/other" && "$cli" continue claude next </dev/null); then exit 1; fi
if (cd "$HOME/my project" && "$cli" continue claude missing </dev/null); then exit 1; fi
if (cd "$HOME/my project" && "$cli" continue codex next </dev/null); then exit 1; fi
test ! -e "$HOME/resumed"
chat 22222222-2222-4222-8222-222222222222 cli 'Older chat' 202601021130
pick() { (cd "$HOME/my project" && CLI="$cli" PICK="$1" expect -c 'set timeout 9; spawn $env(CLI) continue claude next; expect "which one"; send "$env(PICK)\r"; expect eof'); }
[[ $(pick 2) == *'Older chat  (old, 11:30)'* ]] || exit 1
[[ $(cat "$HOME/resumed") == *'|--resume|'*22222222-2222-4222-8222-222222222222.jsonl'|' ]] || exit 1
rm "$HOME/resumed"
[[ $(pick 9) == *'no such conversation'* ]] || exit 1
test ! -e "$HOME/resumed"
[[ $("$cli" data) == *"continue claude next"* ]] || exit 1
# The newer copy of the same chat wins, and the default directory needs no override.
mkdir "$HOME/.claude"
"$cli" link claude default "$HOME/.claude"
copy="$HOME/.claude/projects/$(basename "$chats")"
mkdir -p "$copy"
cp "$chats/$good.jsonl" "$copy/"
touch -t 202601021500 "$copy/$good.jsonl"
(cd "$HOME/my project" && "$cli" continue claude default </dev/null)
[[ $(cat "$HOME/resumed") == "|$folder|--resume|$copy/$good.jsonl|" ]] || exit 1
accent="$HOME/An"$'\xcc\x83'"o"
mkdir "$accent"
mkdir -p "$(dirname "$chats")/$(cd "$HOME" && pwd -P | tr -c 'A-Za-z0-9\n' '-')-A-o"
cp "$chats/$good.jsonl" "$(dirname "$chats")"/*-A-o/
(cd "$accent" && "$cli" continue claude next </dev/null)
[[ $(cat "$HOME/resumed") == *"-A-o/$good.jsonl|" ]] || exit 1
rm "$HOME/resumed"
long="$HOME/$(printf 'x%.0s' {1..200})"
mkdir "$long"
said=$(cd "$long" && "$cli" continue claude next </dev/null 2>&1) && exit 1
[[ "$said" == *'too long'* && ! -e "$HOME/resumed" ]] || exit 1
printf '%s\n' "$real" > "$HOME/bin/claude"
rm -r "$target" "$HOME/Library/Application Support/Cronos/Profiles/claude/"{old,default}
echo 'PASS: continue a conversation in another profile without copying or changing it'
printf 'claude\nwork\ny\n\n' | "$cli" setup
test -f "$HOME/login-ok"
if "$cli" add claude work || "$cli" add claude ../escape; then exit 1; fi
printf 'codex\nhome\ny\nn\n' | "$cli" setup
test -f "$HOME/login-codex"
hook=$(plutil -extract statusLine.command raw "$HOME/Library/Application Support/Cronos/Profiles/claude/work/settings.json")
printf '{"rate_limits":{"seven_day":{"used_percentage":9}},"transcript":"do-not-store"}' | /bin/bash -c "$hook"
"$cli" refresh
test ! -e "$HOME/cloud-contacted"
result=$("$cli" data)
[[ "$result" == *'"left":91'* && "$result" == *'"left":75'* && "$result" == *'"left":60'* && "$result" != *project* ]] || exit 1
! grep -rE 'do-not-store|fixture' "$HOME/Library" || exit 1
"$cli" cloud demo-project
"$cli" refresh
"$cli" data | grep -q RUNNING
"$cli" cloud off
[[ $("$cli" data) != *project* ]] || exit 1
echo 'PASS: onboarding, profile isolation, both quota sources, cloud opt-in/out'
cat > "$HOME/bin/aws" <<'SH'
#!/bin/bash
[[ "$1 $2" == "ec2 describe-instances" ]] || exit 8
touch "$HOME/aws-contacted"
echo '[]'
SH
chmod +x "$HOME/bin/aws"
printf 'skip\naws\ndemo\nus-east-1\nn\n' | "$cli" setup
"$cli" refresh
test ! -e "$HOME/aws-contacted"
"$cli" data | grep -q '"billingOnly":true'
printf 'skip\naws\ndemo\nus-east-1\ny\n' | "$cli" setup
"$cli" refresh-cloud
test -f "$HOME/aws-contacted"
"$cli" data | grep -q '"machines":\[\]'
"$cli" cloud off
echo 'PASS: AWS billing only, no machines, opt-out'
