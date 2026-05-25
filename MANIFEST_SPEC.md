# MANIFEST_SPEC — kvm-agent-skills manifest schema (v1)

This document is the **canonical schema** for `manifest.toml` files describing
skills published to the KVM Agent Hub. The Hub host (`kvmd` in the parent KVM
repo) validates every manifest against this spec before loading a skill.

> Status: v1 (initial). Changes to required fields require a bump of the top-
> level `spec_version` field.

---

## 1. Top-level layout

```toml
spec_version = "1"

[skill]
id            = "<reverse-dns id>"        # required, unique
version       = "<semver>"                # required, semver
source        = "<trust tier>"            # required, see §3
capabilities  = ["screen.read", ...]      # required, see §4
intents       = ["<intent>", ...]         # required, ≥1
license       = "Apache-2.0"              # required
homepage      = "https://..."             # optional
description   = "one-line summary"        # required

[run]
type          = "wasm | binary | prompt-template | hybrid"   # required
entry         = "<path | template ref>"                      # required
sha256        = "<hex>"                                      # required for wasm/binary

[run.limits]
memory_mb     = 64                        # optional, default 64
timeout_ms    = 5000                      # optional, default 5000

[[examples]]                              # optional, recommended
intent        = "click login button"
expected      = "skill emits hid.click at the OCR-found 'Login' box"
```

## 2. Required fields summary

| Field | Type | Required |
|------|------|----------|
| `spec_version` | string | yes |
| `skill.id` | string (reverse-dns) | yes |
| `skill.version` | string (semver) | yes |
| `skill.source` | enum (§3) | yes |
| `skill.capabilities` | string[] (§4) | yes |
| `skill.intents` | string[] (≥1) | yes |
| `skill.license` | string | yes |
| `skill.description` | string | yes |
| `run.type` | enum (§5) | yes |
| `run.entry` | string | yes |
| `run.sha256` | hex string | conditional (wasm/binary) |

## 3. Trust tiers (`skill.source`)

The host treats skills differently based on declared trust tier. The Hub
**does not blindly trust** this field — at publish time the registry stamps
a verified tier; the manifest value must match.

| Tier | Meaning | Default permission posture |
|------|---------|---------------------------|
| `first-party` | Authored by the KVM project itself | Auto-approve declared capabilities |
| `org` | Authored by a registered organisation (signed) | Auto-approve `screen.read`, `ocr.read`, `audit.read`; human gate for `hid.write`, `llm.call` |
| `community` | Open-community contribution, no signing requirement | Human gate for **all** capabilities on first install |
| `untrusted` | Sideloaded / unsigned / failed verification | Refused unless user passes explicit `--allow-untrusted` |

## 4. Capability whitelist (`skill.capabilities`)

Only the following capability strings are accepted. Any other value → validator
rejects the manifest. The list is intentionally narrow.

| Capability | What it grants |
|------------|----------------|
| `screen.read` | Read framebuffer captures (PNG/JPEG bytes) from the KVM HDMI input |
| `ocr.read` | Receive OCR results (text + bbox) produced by the host OCR pipeline |
| `hid.write` | Emit synthetic mouse / keyboard events through the KVM HID channel |
| `llm.call` | Issue prompts to the configured LLM provider via the host gateway |
| `audit.read` | Read the audit log (read-only, redacted by host privacy layer) |

## 5. Run types (`run.type`)

| Type | Semantics | `run.entry` meaning |
|------|-----------|---------------------|
| `wasm` | WASI module loaded into the host wasmtime sandbox | path to `.wasm` |
| `binary` | Native ELF binary, executed in a seccomp+namespace sandbox | path to ELF |
| `prompt-template` | Pure LLM prompt template, no code execution | path to `.tmpl` |
| `hybrid` | Combination (e.g. WASM pre-/post-processor + prompt template) | path to manifest entry section |

## 6. Example — complete manifest

```toml
spec_version = "1"

[skill]
id           = "kvm.first-party.click-by-ocr-text"
version      = "0.1.0"
source       = "first-party"
capabilities = ["screen.read", "ocr.read", "hid.write"]
intents      = ["click the button labelled X", "click text X on screen"]
license      = "Apache-2.0"
homepage     = "https://github.com/qiurui144/kvm-agent-skills"
description  = "Find on-screen text via OCR and click its bounding box centre."

[run]
type   = "wasm"
entry  = "dist/click_by_ocr_text.wasm"
sha256 = "0000000000000000000000000000000000000000000000000000000000000000"

[run.limits]
memory_mb  = 32
timeout_ms = 3000

[[examples]]
intent   = "click the Login button"
expected = "OCR locates 'Login', HID click event emitted at bbox centre"
```

## 7. Validation

Validate locally with `tools/skill-validator.sh skills/<name>/manifest.toml`.
CI runs the same script on every PR.

## 8. Versioning

Breaking changes to required fields → bump `spec_version`. Backward-compatible
additions (new optional fields, new run.type) are allowed within a major
`spec_version`.
