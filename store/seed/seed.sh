#!/usr/bin/env sh
# Seeds a clean WordPress container with WooCommerce + demo products.
# Idempotent — safe to re-run.
# Usage (from store/):  ./seed/seed.sh
set -eu

cd "$(dirname "$0")/.."

if [ ! -f .env ]; then
  echo "!! Copy .env.example to .env first."
  exit 1
fi
set -a; . ./.env; set +a

# Canonical URL — derived from $DOMAIN in .env. This goes into the DB at
# first install. wp-config.php also defines WP_HOME/WP_SITEURL constants from
# the same $DOMAIN, so the DB and constants match.
: "${DOMAIN:=demo-store.loomal.ai}"
WP_URL="https://${DOMAIN}"

# ---- helpers ---------------------------------------------------------------

dc() { docker compose "$@"; }

wp() { dc exec -T wpcli wp "$@"; }

log() { printf "\n==> %s\n" "$*"; }

# ---- bring the stack up ----------------------------------------------------

log "Starting containers"
dc up -d db wordpress wpcli >/dev/null

log "Waiting for MariaDB to be healthy"
until [ "$(dc ps --format '{{.Service}}\t{{.Health}}' | awk '$1=="db"{print $2}')" = "healthy" ]; do
  sleep 2
done

log "Waiting for WordPress filesystem"
until dc exec -T wordpress sh -c 'test -f /var/www/html/wp-includes/version.php' 2>/dev/null; do
  sleep 2
done

log "Waiting for wpcli sidecar"
until dc exec -T wpcli wp --info >/dev/null 2>&1; do
  sleep 2
done

# ---- install + configure ---------------------------------------------------

log "Ensuring wp-config.php points at the 'db' service"
if ! wp config get DB_HOST --quiet 2>/dev/null | grep -q '^db'; then
  wp config create \
    --dbname="$DB_NAME" \
    --dbuser="$DB_USER" \
    --dbpass="$DB_PASSWORD" \
    --dbhost=db:3306 \
    --force \
    --skip-check
fi

if wp core is-installed >/dev/null 2>&1; then
  log "WordPress already installed — skipping core install"
else
  log "Installing WordPress core"
  wp core install \
    --url="$WP_URL" \
    --title="$WP_TITLE" \
    --admin_user="$WP_ADMIN_USER" \
    --admin_password="$WP_ADMIN_PASSWORD" \
    --admin_email="$WP_ADMIN_EMAIL" \
    --skip-email
fi

log "Upgrading WordPress core to the latest stable"
wp core update --force
wp core update-db

log "Activating plugins + theme (pre-installed in the Docker image)"
wp plugin activate woocommerce
wp theme activate storefront
[ -n "${STRIPE_TEST_SECRET_KEY:-}" ] && wp plugin activate woocommerce-gateway-stripe || true

# URL is now hardcoded in wp-config.php via WORDPRESS_CONFIG_EXTRA
# (docker-compose.yml) — no mu-plugin needed. DB values are ignored.

# ---- shop config -----------------------------------------------------------

log "Configuring shop basics"
wp option update woocommerce_store_address "1 Demo Way"
wp option update woocommerce_store_city "San Francisco"
wp option update woocommerce_default_country "US:CA"
wp option update woocommerce_store_postcode "94103"
wp option update woocommerce_currency "USD"
wp option update woocommerce_allow_tracking "no"

log "Enabling guest checkout + signup during checkout"
wp option update woocommerce_enable_guest_checkout "yes"
wp option update woocommerce_enable_signup_and_login_from_checkout "yes"
wp option update woocommerce_enable_myaccount_registration "yes"

log "Enabling Cash-on-Delivery (fallback gateway)"
wp option update woocommerce_cod_settings \
  '{"enabled":"yes","title":"Cash on delivery","description":"Pay with cash upon delivery."}' \
  --format=json

if [ -n "${STRIPE_TEST_SECRET_KEY:-}" ]; then
  log "Configuring Stripe (TEST mode)"
  wp option update woocommerce_stripe_settings "{
    \"enabled\":\"yes\",
    \"title\":\"Credit Card\",
    \"testmode\":\"yes\",
    \"test_publishable_key\":\"$STRIPE_TEST_PUBLISHABLE_KEY\",
    \"test_secret_key\":\"$STRIPE_TEST_SECRET_KEY\",
    \"capture\":\"yes\",
    \"payment_request\":\"no\"
  }" --format=json
fi

if [ -n "${SES_SMTP_USER:-}" ] && [ -n "${SES_SMTP_PASSWORD:-}" ]; then
  log "Activating WP Mail SMTP + configuring Amazon SES"
  wp plugin activate wp-mail-smtp

  wp option update wp_mail_smtp "{
    \"mail\": {
      \"from_email\": \"$SES_FROM_EMAIL\",
      \"from_name\": \"$SES_FROM_NAME\",
      \"mailer\": \"smtp\",
      \"return_path\": false,
      \"from_email_force\": true,
      \"from_name_force\": true
    },
    \"smtp\": {
      \"host\": \"$SES_SMTP_HOST\",
      \"port\": $SES_SMTP_PORT,
      \"encryption\": \"tls\",
      \"autotls\": true,
      \"auth\": true,
      \"user\": \"$SES_SMTP_USER\",
      \"pass\": \"$SES_SMTP_PASSWORD\"
    }
  }" --format=json

  log "Sending a test email to verify SES"
  wp eval "wp_mail('$SES_FROM_EMAIL', 'Loomal Store SMTP test', 'If you see this, SES is wired up.');" \
    && echo "  (test email dispatched to $SES_FROM_EMAIL)" \
    || echo "  (test email failed — check SES creds / verified sender)"
else
  log "No SES credentials set — skipping SMTP (WordPress default mail will be silently dropped)"
fi

log "Clearing any existing demo products"
EXISTING=$(wp post list --post_type=product --field=ID 2>/dev/null | tr '\r' ' ' || true)
if [ -n "$EXISTING" ]; then
  # shellcheck disable=SC2086
  wp post delete $EXISTING --force >/dev/null
fi

log "Importing demo products"
wp eval-file /seed/import_products.php

log "Flushing permalinks"
wp rewrite structure '/%postname%/' --hard >/dev/null
wp rewrite flush --hard >/dev/null

echo ""
echo "============================================================"
echo " Store ready"
echo "   Storefront : $WP_URL/shop"
echo "   Admin      : $WP_URL/wp-admin  ($WP_ADMIN_USER / $WP_ADMIN_PASSWORD)"
echo "============================================================"
echo ""
