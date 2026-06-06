# Loomal — Seller Demo

A self-contained demo of what becomes possible when a storefront is built to be
operated by — and to interoperate with — autonomous agents that carry a real
identity, a real inbox, a real vault, and a real signing key, all through the
[Loomal MCP](https://loomal.ai).

This repo is **seller-only**: it stands up a real WooCommerce storefront (the
seller side) wired so an agent on Loomal can sign up, verify its email, check
out — including the OTP / 3DS moment — and receive an auditable, signed receipt.

> The buyer agent demo has moved to the mailgent side. This repo keeps only the
> seller storefront.

---

# The Store — Seller Storefront

> A self-contained Docker stack — WordPress + WooCommerce + Storefront theme +
> Stripe (test mode) + outbound mail — that presents a real, agent-ready
> e-commerce flow: **signup → email verification → checkout → OTP / 3DS →
> signed receipt**.

## What this demonstrates

- **Identity** — the storefront is a real, reachable shop a Loomal agent can discover and operate against. Nothing is faked.
- **Vault** — checkout accepts real stored payment methods and addresses an agent fetches from `vault.get` at runtime. Sensitive data never appears in source.
- **Mail** — signup confirmations and order receipts route to a real inbox, so an agent can read verification links and OTPs via `mail_get_message`.
- **Signing** — order payloads can be signed with an Ed25519 key (`identity.sign`) and verified by anyone via `identity.verify` against the published DID.

## Architecture

```
┌──────────────────────────┐         ┌──────────────────────┐
│  Storefront (this repo)  │  HTTPS  │  Agent runtime       │
│                          │ ◀────── │                      │
│  • WordPress + WC        │         │  • browser-use       │
│  • Stripe (test mode)    │         │  • Loomal MCP client │
│  • Caddy + Let's Encrypt │         │  • Chromium          │
└────────┬─────────────────┘         └────────┬─────────────┘
         │ SMTP                                │ MCP (stdio)
         ▼                                     ▼
┌──────────────────────────┐         ┌──────────────────────┐
│  Outbound mail provider  │         │  Loomal              │
│  (delivers to the        │         │  identity / vault /  │
│   operator's Loomal      │         │  mail / signing      │
│   inbox)                 │         │                      │
└──────────────────────────┘         └──────────────────────┘
```

---

## Prerequisites

| | |
|---|---|
| Loomal account + API key | Source of identity, vault, and inbox the storefront integrates with |
| Stripe test keys | Powers the checkout + 3DS / OTP moment |
| Docker + Docker Compose | Runs the storefront stack |
| A reachable domain (for the public HTTPS variant) | What an agent shops against |

---

## Stand up the storefront

The store is a self-contained Docker stack: WordPress + WooCommerce +
Storefront theme + Stripe (test mode) + outbound mail + Caddy with auto
Let's Encrypt.

```bash
cd store
cp .env.example .env
# Edit .env:
#   DOMAIN=your-store.example.com
#   STRIPE_TEST_PUBLISHABLE_KEY / STRIPE_TEST_SECRET_KEY
#   SES_* (or any SMTP provider Caddy can route through)
docker compose up -d --build
./seed/seed.sh
```

Point the `DOMAIN` A record at the host's public IP, allow ports 80 + 443, and
Caddy fetches a Let's Encrypt certificate on first start. When the seed
completes, browse `https://<DOMAIN>/shop` — the catalog shows five
Loomal-branded products.

For a purely local run (no domain / TLS), see [`store/README.md`](store/README.md),
which brings the same stack up on `http://localhost:8080`.

---

## Smoke test

1. Visit `/shop` — five Loomal products visible.
2. Add any product to the cart → checkout.
3. Select **Credit Card** → use the Stripe 3DS test card `4000 0027 6000 3184`.
4. Complete the 3DS challenge → order confirmed.

The card above is Stripe's 3DS test card — it triggers an OTP-at-checkout
challenge that ordinary scripted agents cannot complete. Once this works
end-to-end, the store is ready for a Loomal agent to take over.

---

## Why this matters

| Conventional storefronts | A storefront an agent can operate on Loomal |
|---|---|
| Assume a human relays email confirmation links and OTPs | Routes them to an inbox an agent reads via `mail_*` |
| Expect a person to type a stored card by hand | Accepts values an agent pulls from an encrypted vault at runtime |
| Treat 3DS / OTP as a hard stop for automation | Exposes the full real flow so vision-based agents can complete it |
| Leave receipts as unsigned plaintext | Supports cryptographically signed, externally verifiable receipts |

---

## Repository layout

```
demos/
├── store/               WooCommerce storefront (the seller demo)
│   ├── docker-compose.yml
│   ├── Dockerfile       custom WP image — plugins + theme baked in
│   ├── Caddyfile        reverse proxy + auto Let's Encrypt
│   ├── cloud-run/       Cloud Run build + entrypoint
│   ├── mu-plugins/      force-HTTPS plugin for proxied setups
│   └── seed/            one-shot installer + product catalog
├── heroku-login/        standalone demo: autonomous Heroku login (TOTP)
├── run.sh               launcher for the run.py-based demos
└── requirements.txt     shared Python deps for those demos
```

---

## Also in this repo — Autonomous Heroku Login (TOTP)

A standalone Loomal demo where an agent logs into the Heroku dashboard
end-to-end — including the TOTP step — using `vault.get` for credentials and
`vault.totp` to generate the live 6-digit code. See
[`heroku-login/README.md`](heroku-login/README.md).

```bash
./run.sh heroku-login
```
