#!/usr/bin/env bash
# skill-validator.sh — validate kvm-agent-skills manifest.toml against
# MANIFEST_SPEC.md (v1).
#
# Usage:   tools/skill-validator.sh <path/to/manifest.toml> [<path2> ...]
# Exit 0 = all manifests valid; exit 1 = at least one invalid (with reason).
#
# Intentionally written in pure bash + grep/awk so it runs in any CI image
# (no python/toml CLI dependency). Parser is a lightweight TOML subset that
# covers our spec: top-level keys, [skill] / [run] / [run.limits] tables and
# [[examples]] arrays-of-tables.
#
# SPDX-License-Identifier: Apache-2.0
set -u

ALLOWED_SOURCES=("first-party" "org" "community" "untrusted")
ALLOWED_CAPS=("screen.read" "ocr.read" "hid.write" "llm.call" "audit.read")
ALLOWED_RUN_TYPES=("wasm" "binary" "prompt-template" "hybrid")

# ---- helpers ----------------------------------------------------------------

fail() {
  echo "INVALID: $1: $2" >&2
  invalid_count=$((invalid_count + 1))
  return 1
}

# Strip inline comments (# ...), leading/trailing whitespace, and surrounding
# double quotes. Operates on a single value string.
clean_value() {
  local v="$1"
  v="${v%%#*}"
  v="${v#"${v%%[![:space:]]*}"}"
  v="${v%"${v##*[![:space:]]}"}"
  if [[ "$v" == \"*\" ]]; then
    v="${v#\"}"
    v="${v%\"}"
  fi
  printf '%s' "$v"
}

# Extract a scalar string value from a TOML section. Args: file, section, key.
# Returns empty if not found.
get_value() {
  local file="$1" section="$2" key="$3"
  awk -v section="$section" -v key="$key" '
    BEGIN { in_section = (section == "") ? 1 : 0 }
    /^[[:space:]]*#/ { next }
    /^[[:space:]]*\[\[/ { in_section = 0; next }
    /^[[:space:]]*\[/ {
      gsub(/[[:space:]]/, "")
      cur = $0
      sub(/^\[/, "", cur); sub(/\]$/, "", cur)
      in_section = (cur == section) ? 1 : 0
      next
    }
    in_section && match($0, /^[[:space:]]*[A-Za-z0-9_]+[[:space:]]*=/) {
      k = $0
      sub(/[[:space:]]*=.*$/, "", k)
      gsub(/[[:space:]]/, "", k)
      if (k == key) {
        v = $0
        sub(/^[^=]*=[[:space:]]*/, "", v)
        print v
        exit
      }
    }
  ' "$file"
}

# Extract an inline-or-multiline array value, e.g.
#   `capabilities = ["a", "b"]`  or
#   `intents = [
#      "x",
#      "y",
#    ]`
# Prints one element per line (quotes + commas stripped).
get_array() {
  local file="$1" section="$2" key="$3"
  awk -v section="$section" -v key="$key" '
    BEGIN { in_section = (section == "") ? 1 : 0; in_array = 0 }
    {
      line = $0
      sub(/[[:space:]]*#.*$/, "", line)        # strip comments
    }
    in_array {
      buf = buf " " line
      if (index(line, "]") > 0) {
        in_array = 0
        n = split(buf, arr, ",")
        for (i = 1; i <= n; i++) {
          v = arr[i]
          gsub(/[\[\]]/, "", v)
          sub(/^[[:space:]]+/, "", v)
          sub(/[[:space:]]+$/, "", v)
          gsub(/^"|"$/, "", v)
          if (v != "") print v
        }
        buf = ""
      }
      next
    }
    /^[[:space:]]*\[\[/ { in_section = 0; next }
    /^[[:space:]]*\[/ {
      s = $0
      gsub(/[[:space:]]/, "", s)
      sub(/^\[/, "", s); sub(/\]$/, "", s)
      in_section = (s == section) ? 1 : 0
      next
    }
    in_section && match(line, /^[[:space:]]*[A-Za-z0-9_]+[[:space:]]*=[[:space:]]*\[/) {
      k = line
      sub(/[[:space:]]*=.*$/, "", k)
      gsub(/[[:space:]]/, "", k)
      if (k != key) next
      v = line
      sub(/^[^=]*=[[:space:]]*/, "", v)
      buf = v
      if (index(v, "]") > 0) {
        n = split(buf, arr, ",")
        for (i = 1; i <= n; i++) {
          val = arr[i]
          gsub(/[\[\]]/, "", val)
          sub(/^[[:space:]]+/, "", val)
          sub(/[[:space:]]+$/, "", val)
          gsub(/^"|"$/, "", val)
          if (val != "") print val
        }
        buf = ""
      } else {
        in_array = 1
      }
    }
  ' "$file"
}

in_list() {
  local needle="$1"; shift
  for x in "$@"; do
    [[ "$x" == "$needle" ]] && return 0
  done
  return 1
}

# ---- per-manifest validation ------------------------------------------------

validate_one() {
  local file="$1"
  local ok=1

  if [[ ! -f "$file" ]]; then
    fail "$file" "file not found"
    return 1
  fi

  # spec_version (top-level)
  local spec_version
  spec_version=$(get_value "$file" "" "spec_version")
  spec_version=$(clean_value "$spec_version")
  if [[ -z "$spec_version" ]]; then
    fail "$file" "missing required field spec_version"; ok=0
  elif [[ "$spec_version" != "1" ]]; then
    fail "$file" "unsupported spec_version='$spec_version' (expected '1')"; ok=0
  fi

  # [skill] required scalars
  local id version source license description
  id=$(clean_value "$(get_value "$file" "skill" "id")")
  version=$(clean_value "$(get_value "$file" "skill" "version")")
  source=$(clean_value "$(get_value "$file" "skill" "source")")
  license=$(clean_value "$(get_value "$file" "skill" "license")")
  description=$(clean_value "$(get_value "$file" "skill" "description")")

  [[ -z "$id" ]] && { fail "$file" "missing required field skill.id"; ok=0; }
  [[ -z "$version" ]] && { fail "$file" "missing required field skill.version"; ok=0; }
  [[ -z "$source" ]] && { fail "$file" "missing required field skill.source"; ok=0; }
  [[ -z "$license" ]] && { fail "$file" "missing required field skill.license"; ok=0; }
  [[ -z "$description" ]] && { fail "$file" "missing required field skill.description"; ok=0; }

  # source enum
  if [[ -n "$source" ]] && ! in_list "$source" "${ALLOWED_SOURCES[@]}"; then
    fail "$file" "skill.source='$source' not in {${ALLOWED_SOURCES[*]}}"; ok=0
  fi

  # version semver shape (lenient: N.N.N with optional pre-release)
  if [[ -n "$version" && ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+].+)?$ ]]; then
    fail "$file" "skill.version='$version' not a valid semver"; ok=0
  fi

  # capabilities — required, non-empty, all within whitelist
  local caps
  caps=$(get_array "$file" "skill" "capabilities")
  if [[ -z "$caps" ]]; then
    fail "$file" "missing required field skill.capabilities (or empty array)"; ok=0
  else
    while IFS= read -r cap; do
      [[ -z "$cap" ]] && continue
      if ! in_list "$cap" "${ALLOWED_CAPS[@]}"; then
        fail "$file" "capability '$cap' not in whitelist {${ALLOWED_CAPS[*]}}"; ok=0
      fi
    done <<< "$caps"
  fi

  # intents — required, non-empty
  local intents
  intents=$(get_array "$file" "skill" "intents")
  if [[ -z "$intents" ]]; then
    fail "$file" "missing required field skill.intents (need at least 1)"; ok=0
  fi

  # [run] required scalars
  local run_type run_entry run_sha
  run_type=$(clean_value "$(get_value "$file" "run" "type")")
  run_entry=$(clean_value "$(get_value "$file" "run" "entry")")
  run_sha=$(clean_value "$(get_value "$file" "run" "sha256")")

  [[ -z "$run_type" ]] && { fail "$file" "missing required field run.type"; ok=0; }
  [[ -z "$run_entry" ]] && { fail "$file" "missing required field run.entry"; ok=0; }

  if [[ -n "$run_type" ]] && ! in_list "$run_type" "${ALLOWED_RUN_TYPES[@]}"; then
    fail "$file" "run.type='$run_type' not in {${ALLOWED_RUN_TYPES[*]}}"; ok=0
  fi

  # sha256 required for wasm / binary (zero-sha placeholder accepted in v1)
  if [[ "$run_type" == "wasm" || "$run_type" == "binary" ]]; then
    if [[ -z "$run_sha" ]]; then
      fail "$file" "run.sha256 required for run.type=$run_type"; ok=0
    elif [[ ! "$run_sha" =~ ^[0-9a-fA-F]{64}$ ]]; then
      fail "$file" "run.sha256='$run_sha' not a 64-char hex digest"; ok=0
    fi
  fi

  if [[ $ok -eq 1 ]]; then
    echo "OK: $file"
  fi
  return 0
}

# ---- main -------------------------------------------------------------------

if [[ $# -eq 0 ]]; then
  echo "usage: $0 <manifest.toml> [<manifest.toml> ...]" >&2
  exit 2
fi

invalid_count=0
for f in "$@"; do
  validate_one "$f" || true
done

if [[ $invalid_count -gt 0 ]]; then
  echo "FAIL: $invalid_count invalid manifest(s)" >&2
  exit 1
fi
echo "PASS: all manifests valid"
exit 0
