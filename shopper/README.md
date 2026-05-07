# Loomal Autonomous Shopper — browser-use edition

Pure intent-based agent. No selectors, no step-by-step workflow — just identity + goal + tools.

## Setup

```bash
cd demo/shopper
uv venv .venv --python=3.11
source .venv/bin/activate
uv pip install "browser-use>=0.3.0" python-dotenv
cp .env.example .env
# fill in OPENAI_API_KEY, LOOMAL_API_KEY
```

## Run

```bash
python run.py
```

## Why this works

- **Vision-based**: browser-use takes screenshots + accessibility tree on every step. No brittle selectors. Handles Stripe iframes natively.
- **Pure intent prompt**: the agent is told *what* to achieve, not *how*. It discovers its own credentials via Loomal MCP and fills forms adaptively.
- **Native MCP support**: `MCPClient.register_to_tools()` pipes Loomal's `identity_whoami`, `vault_*`, `mail_*`, `identity_sign` directly into browser-use's action layer.
