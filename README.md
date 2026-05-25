# kvm-agent-skills

> KVM Agent skill marketplace + manifest standard.
> A "skill" = a single declarative recipe that the KVM Agent Hub can
> install + run with capability-scoped authority (per KVM main
> `agents/kvm-agent-rs/` governance design).

## What's a skill

A skill manifest tells the Agent Hub:
- What the skill does (1-line + long description)
- What capabilities it needs (`screen.read`, `hid.write`, `ocr.read`, `llm.call`, …)
- Which intents it claims to handle (e.g. "open Chrome", "登录 VPN")
- The control flow (state machine / prompt template / linked binary)
- Trust tier (first-party / org / community / untrusted)

Example minimal skill:

```toml
# manifest.toml
[skill]
id = "click-by-ocr-text"
version = "0.1.0"
source = "first-party"  # one of: first-party | org | community | untrusted

[capabilities]
required = ["screen.read", "ocr.read", "hid.write"]

[intents]
patterns = [
    "点击 *",
    "click *",
]

[run]
type = "wasm"  # one of: wasm | binary | prompt-template | hybrid
entry = "./build/click-by-ocr.wasm"
```

## Repo layout

```
kvm-agent-skills/
├── README.md                    # this file
├── MANIFEST_SPEC.md             # full manifest schema (TOML JSON-schema)
├── skills/
│   ├── click-by-ocr-text/       # individual skill subdirs
│   │   ├── manifest.toml
│   │   ├── README.md
│   │   ├── src/
│   │   └── tests/
│   └── ...
└── tools/
    └── skill-validator.sh       # CI manifest schema validation
```

## Install a skill on a KVM device

```bash
# Place skill manifest in /etc/kvm/agents.d/
sudo cp -r skills/click-by-ocr-text /etc/kvm/agents.d/
sudo systemctl restart kvm-server  # picks up new skills via manifest scan
```

## Contribute a skill

PR to this repo. CI validates:
1. Manifest schema (no missing required fields, valid capability names)
2. No declared capability exceeds `untrusted` baseline unless source=first-party
3. Build artifact reproduces from `src/` via Docker (`kvm-build-env`)
4. Test suite passes

## License

Apache-2.0 — see [LICENSE](./LICENSE). Each individual skill MAY declare
its own license in `skills/<id>/LICENSE`, but defaults to Apache-2.0.

## Related

- [KVM main repo](https://github.com/qiurui144/KVM) — Agent Hub + governance
- KVM main `agents/kvm-agent-rs/crates/agenthub` — manifest scanner
