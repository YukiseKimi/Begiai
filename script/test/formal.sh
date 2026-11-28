#!/bin/bash
# The formal lane: model-checks Verification/*/ with TLC (TLA+).
# Each model's real.cfg must pass; each other .cfg is a broken variant of the code and
# must fail on the invariant its first line names. A covered file whose git blob differs
# from the model's COVERAGE record is reported, so the model is checked against the code again.
set -uo pipefail
cd "$(dirname "$0")/../.."

TLA_VERSION=1.7.4
TLA_SHA256=936a262061c914694dfd669a543be24573c45d5aa0ff20a8b96b23d01e050e88
TOOLS="$HOME/Library/Caches/Begiai/tla"
JAR="$TOOLS/tla2tools-$TLA_VERSION.jar"
JAVA=${JAVA:-/opt/homebrew/opt/openjdk/bin/java}

[[ -x $JAVA ]] || { echo "RED formal · no Java at $JAVA · install it with: brew install openjdk"; exit 69; }
if [[ ! -f $JAR ]]; then
  mkdir -p "$TOOLS"
  tmp=$(mktemp -d)
  curl -fsSL -o "$tmp/tla2tools.jar" "https://github.com/tlaplus/tlaplus/releases/download/v$TLA_VERSION/tla2tools.jar" ||
    { echo "RED formal · could not download tla2tools.jar $TLA_VERSION"; exit 69; }
  [[ $(shasum -a 256 "$tmp/tla2tools.jar" | cut -d' ' -f1) == "$TLA_SHA256" ]] ||
    { echo "RED formal · tla2tools.jar $TLA_VERSION does not match its pinned SHA-256"; exit 69; }
  mv "$tmp/tla2tools.jar" "$JAR"
fi

start=$SECONDS failed=0 drift=() runs=0
out=$(mktemp -d)
for dir in Verification/*/; do
  model=$(basename "$dir")
  spec="$dir$model.tla"
  [[ -f $spec ]] || continue
  for cfg in "$dir"*.cfg; do
    name=$(basename "$cfg" .cfg)
    log="$out/$model-$name.log"
    (cd "$dir" && "$JAVA" -XX:+UseParallelGC -cp "$JAR" tlc2.TLC -workers auto -metadir "$out/$model-$name.states" \
      -config "$name.cfg" "$model.tla") > "$log" 2>&1
    runs=$((runs + 1))
    if [[ $name == real ]]; then
      if ! grep -q "No error has been found" "$log"; then
        failed=1
        echo "✗ $model/real · $(grep -m1 -E '^Error: ' "$log" || echo 'TLC did not finish')"
        grep -E '^State [0-9]+: <' "$log" | sed -E 's/^State ([0-9]+): <([A-Za-z]+).*/    \1. \2/'
        echo "  trace: $log · read it with /statechart"
      fi
    else
      want=$(head -1 "$cfg" | sed -nE 's/.*must fail on ([A-Za-z]+).*/\1/p')
      if ! grep -q "Invariant $want is violated" "$log"; then
        failed=1
        echo "✗ $model/$name · this broken variant must fail on $want, and it did not: the check could not catch it"
        echo "  log: $log"
      fi
    fi
  done
  while read -r file blob; do
    [[ -z $file || $file == \#* ]] && continue
    [[ $(git hash-object "$file" 2> /dev/null) == "$blob" ]] || drift+=("$file (model $model)")
  done < "$dir/COVERAGE"
done

if ((failed)); then
  echo "RED formal · $runs model runs · rerun: script/test.sh formal"
  exit 1
fi
if ((${#drift[@]})); then
  echo "RED formal · the models pass, but code they describe changed since they were last checked against it:"
  printf '  %s\n' "${drift[@]}"
  echo "  read the model against the code, change it if the code's steps changed, then move the blob in COVERAGE"
  echo "  (git hash-object <file>) · see .claude/skills/verify-line-pages/SKILL.md"
  exit 3
fi
echo "GREEN formal · $runs model runs (real passes, each broken variant fails) · $((SECONDS - start)) s"
