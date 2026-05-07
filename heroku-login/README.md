# Use Case 2 — Autonomous Heroku Login (TOTP)

An agent logs into the Heroku dashboard end-to-end without any human
intervention — including the TOTP step that ordinarily blocks autonomous
agents at every login.

## What this demonstrates

- **`vault.get`** retrieves the email + password of the Heroku account.
- **`vault.totp`** generates the live 6-digit code from the same vault entry.
- The agent fills the login form, submits it, fills the TOTP challenge with
  the freshly-generated code, and lands on the authenticated dashboard.
- The LLM never sees the email, password, or TOTP value — they are passed as
  `sensitive_data` placeholders that browser-use substitutes at type-time.

## Pre-load the vault

Store one Loomal vault entry containing the Heroku credential. The
TOTP secret is the BASE32 string Heroku displays during 2FA setup
(visible behind the QR code). All three fields go in a single entry:

```jsonc
// vault.store name="heroku" type="LOGIN"
{
  "email":    "you@example.com",
  "password": "<your Heroku password>",
  "totp":     "<BASE32 TOTP secret from Heroku 2FA setup>"
}
```

> Loomal's `vault.totp` tool reads the `totp` field from any vault entry
> and returns the current 6-digit code.

## Setup

```bash
cd heroku-login
uv venv .venv --python=3.11
source .venv/bin/activate
uv pip install "browser-use>=0.3.0" python-dotenv
npx playwright install chromium
cp .env.example .env
# Fill: MODEL_PROVIDER, the matching API key, LOOMAL_API_KEY
```

## Run

```bash
python run.py
```

The agent will:

1. Pre-fetch the Heroku email + password from `vault.get('heroku')`.
2. Pre-fetch a fresh 6-digit code from `vault.totp('heroku')`.
3. Open the Heroku login page in Chromium.
4. Type the email + password (as `<secret>` placeholders).
5. Type the TOTP code on the 2FA challenge screen.
6. Confirm the dashboard loaded.

If Heroku's TOTP code expires between fetch and submission (~30s
window), the agent's retry loop will re-pull a fresh code via the same
MCP tool.

## Why this matters

| Conventional automation | This agent |
|---|---|
| Hardcodes a TOTP secret in code or skips the 2FA step | Reads it from a real vault, generates a live code per attempt |
| Requires a human to relay the code from their phone | Operates fully autonomously |
| TOTP secret persists in environment variables across systems | Stored once in Loomal, retrieved on demand |
