# Loomal Store — Seller Storefront Demo

A self-contained WooCommerce storefront — the **seller** side of a
**Loomal MCP** demo. It stands up a real, agent-ready e-commerce flow:

**signup → email verification → checkout → OTP / 3DS → signed receipt**

Every step that typically blocks an AI agent (confirmation links, OTP codes,
stored payment methods, auditable receipts) is wired so it can be handled by
Loomal primitives — `mail_*`, `vault_*`, `calendar_*`, `identity_*`.

## What spins up

- **WordPress** (latest) at http://localhost:8080 — branded as *Loomal Store*
- **WooCommerce** with 5 Loomal-branded products (hoodie, tee, cap, stickers, notebook)
- **Stripe** gateway in TEST mode (for the 3DS / OTP moment)
- **MariaDB 11** (internal)
- **WP-CLI** sidecar

## Setup

```bash
cd demo
cp .env.example .env
# edit .env: paste Stripe TEST keys from https://dashboard.stripe.com/test/apikeys
docker compose up -d
./seed/seed.sh
```

When seed finishes:

```
Store ready:
  Storefront : http://localhost:8080/shop
  Admin      : http://localhost:8080/wp-admin  (admin / admin123)
```

## Manual smoke test (before wiring the agent)

1. Visit http://localhost:8080/shop — five Loomal products visible
2. Add any product to cart → checkout
3. Select **Credit Card** → use Stripe test card `4000 0027 6000 3184`
4. Complete the 3DS challenge → order confirmed

If that works end-to-end, the store is ready for the Loomal agent to take over.

## Reset

```bash
docker compose down -v    # wipes volumes for a fully clean re-seed
./seed/seed.sh
```

## Next

Once the store is live, we layer on:

1. **SMTP** — route WooCommerce's signup + order emails to a Loomal inbox so
   the agent can read verification links and OTPs via `mail_get_message`.
2. **Agent script** — OWL + Playwright + Loomal MCP driving the store end-to-end.
