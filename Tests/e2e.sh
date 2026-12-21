#!/bin/bash
# Exercise a real installed helper in a fresh home without calling any providers.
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
[[ "$CLAUDE_CONFIG_DIR" == "$HOME/Library/Application Support/Cronos/Profiles/claude/work" ]]
[[ -z "${ANTHROPIC_API_KEY:-}" && -z "${CODEX_HOME:-}" ]]
[[ "$*" == 'auth login' ]] || exit 1
touch "$HOME/login-ok"
SH
cat > "$HOME/bin/codex" <<'SH'
#!/bin/bash
set -eu
[[ "$CODEX_HOME" == "$HOME/Library/Application Support/Cronos/Profiles/codex/home" ]]
[[ -z "${OPENAI_API_KEY:-}" && -z "${CLAUDE_CONFIG_DIR:-}" ]]
if [[ "$*" == "login" ]]; then touch "$HOME/login-codex"; exit 0; fi
[[ "$*" == "app-server" ]]
read -r hello; [[ "$hello" == *initialize* ]]
echo '{"id":1,"result":{}}'
read -r ready; [[ "$ready" == *initialized* ]]
read -r req; [[ "$req" == *account/rateLimits/read* ]]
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
[[ "$result" == *'"left":91'* && "$result" == *'"left":75'* && "$result" == *'"left":60'* && "$result" != *project* ]]
! grep -rE 'do-not-store|fixture' "$HOME/Library" || exit 1
"$cli" cloud demo-project
"$cli" refresh
"$cli" data | grep -q RUNNING
"$cli" cloud off
[[ $("$cli" data) != *project* ]]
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
