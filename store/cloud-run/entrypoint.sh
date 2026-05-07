#!/usr/bin/env bash
# Single-container entrypoint for Cloud Run.
#  1. Bind Apache to $PORT
#  2. Start MariaDB in the background
#  3. Wait for DB, create WP database + user
#  4. Let the upstream WP entrypoint generate wp-config.php
#  5. Seed WP + WooCommerce on first boot (or re-seed products on cold boot)
#  6. Hand off to apache2-foreground
set -euo pipefail

# ---- 1. Apache on $PORT ----------------------------------------------------
PORT="${PORT:-8080}"
sed -ri "s!^Listen 80\$!Listen ${PORT}!g" /etc/apache2/ports.conf
sed -ri "s!:80>!:${PORT}>!g" /etc/apache2/sites-available/000-default.conf

# ---- 2. MariaDB in the background -----------------------------------------
DB_NAME="${WORDPRESS_DB_NAME:-wordpress}"
DB_USER="${WORDPRESS_DB_USER:-wordpress}"
DB_PASS="${WORDPRESS_DB_PASSWORD:-wordpress}"

mkdir -p /var/lib/mysql /var/run/mysqld
chown -R mysql:mysql /var/lib/mysql /var/run/mysqld

if [ ! -d /var/lib/mysql/mysql ]; then
  echo "==> Initializing MariaDB data dir"
  mariadb-install-db --user=mysql --datadir=/var/lib/mysql >/dev/null
fi

echo "==> Starting MariaDB"
mysqld_safe --datadir=/var/lib/mysql --socket=/var/run/mysqld/mysqld.sock --skip-networking=false --bind-address=127.0.0.1 &

echo "==> Waiting for MariaDB"
for i in $(seq 1 30); do
  mysqladmin --socket=/var/run/mysqld/mysqld.sock ping >/dev/null 2>&1 && break
  sleep 1
done

# ---- 3. Create DB + user --------------------------------------------------
mysql --socket=/var/run/mysqld/mysqld.sock -uroot <<SQL
CREATE DATABASE IF NOT EXISTS \`${DB_NAME}\`;
CREATE USER IF NOT EXISTS '${DB_USER}'@'localhost' IDENTIFIED BY '${DB_PASS}';
GRANT ALL ON \`${DB_NAME}\`.* TO '${DB_USER}'@'localhost';
FLUSH PRIVILEGES;
SQL

# Point WordPress at the local socket-based MariaDB.
export WORDPRESS_DB_HOST="localhost:/var/run/mysqld/mysqld.sock"
export WORDPRESS_DB_NAME="$DB_NAME"
export WORDPRESS_DB_USER="$DB_USER"
export WORDPRESS_DB_PASSWORD="$DB_PASS"

# ---- 4. Let the base image write wp-config.php ----------------------------
/usr/local/bin/docker-entrypoint.sh apache2-foreground &
BOOT_PID=$!
until [ -f /var/www/html/wp-config.php ]; do sleep 1; done
kill $BOOT_PID 2>/dev/null || true
wait $BOOT_PID 2>/dev/null || true

cd /var/www/html
chown -R www-data:www-data /var/www/html

wp() { sudo -u www-data wp --path=/var/www/html "$@"; }

# ---- 5. Seed on first boot (WP core install, plugins, products) ----------
if ! wp core is-installed 2>/dev/null; then
  echo "==> First-boot: seeding WordPress + WooCommerce"

  wp core install \
    --url="${WP_URL:-http://localhost:$PORT}" \
    --title="${WP_TITLE:-Loomal Store}" \
    --admin_user="${WP_ADMIN_USER:-admin}" \
    --admin_password="${WP_ADMIN_PASSWORD:-admin123}" \
    --admin_email="${WP_ADMIN_EMAIL:-store@loomal.local}" \
    --skip-email

  wp plugin activate woocommerce
  wp theme activate storefront
  [ -n "${STRIPE_TEST_SECRET_KEY:-}" ] && wp plugin activate woocommerce-gateway-stripe || true
  [ -n "${SES_SMTP_USER:-}" ] && wp plugin activate wp-mail-smtp || true

  # Proxy-aware HTTPS (Cloud Run terminates TLS upstream)
  mkdir -p /var/www/html/wp-content/mu-plugins
  cat > /var/www/html/wp-content/mu-plugins/loomal-ssl-proxy.php <<'PHP'
<?php
if (!empty($_SERVER['HTTP_X_FORWARDED_PROTO']) && $_SERVER['HTTP_X_FORWARDED_PROTO'] === 'https') {
    $_SERVER['HTTPS'] = 'on';
}
PHP
  chown -R www-data:www-data /var/www/html/wp-content/mu-plugins

  wp option update woocommerce_currency "USD"
  wp option update woocommerce_default_country "US:CA"
  wp option update woocommerce_enable_guest_checkout "yes"
  wp option update woocommerce_enable_signup_and_login_from_checkout "yes"
  wp option update woocommerce_enable_myaccount_registration "yes"
  wp option update woocommerce_cod_settings \
    '{"enabled":"yes","title":"Cash on delivery"}' --format=json

  if [ -n "${STRIPE_TEST_SECRET_KEY:-}" ]; then
    wp option update woocommerce_stripe_settings "{
      \"enabled\":\"yes\",
      \"title\":\"Credit Card\",
      \"testmode\":\"yes\",
      \"test_publishable_key\":\"${STRIPE_TEST_PUBLISHABLE_KEY:-}\",
      \"test_secret_key\":\"${STRIPE_TEST_SECRET_KEY}\",
      \"capture\":\"yes\",
      \"payment_request\":\"no\"
    }" --format=json
  fi

  if [ -n "${SES_SMTP_USER:-}" ]; then
    wp option update wp_mail_smtp "{
      \"mail\":{
        \"from_email\":\"${SES_FROM_EMAIL}\",
        \"from_name\":\"${SES_FROM_NAME:-Loomal Store}\",
        \"mailer\":\"smtp\",
        \"from_email_force\":true,
        \"from_name_force\":true
      },
      \"smtp\":{
        \"host\":\"${SES_SMTP_HOST}\",
        \"port\":${SES_SMTP_PORT:-587},
        \"encryption\":\"tls\",
        \"autotls\":true,
        \"auth\":true,
        \"user\":\"${SES_SMTP_USER}\",
        \"pass\":\"${SES_SMTP_PASSWORD:-}\"
      }
    }" --format=json
  fi

  wp rewrite structure '/%postname%/' --hard || true
  wp rewrite flush --hard || true
fi

# ---- 5b. Re-import products if uploads are empty (ephemeral FS) ----------
UPLOADS_DIR=/var/www/html/wp-content/uploads
mkdir -p "$UPLOADS_DIR"
chown -R www-data:www-data "$UPLOADS_DIR"
if [ -z "$(ls -A "$UPLOADS_DIR" 2>/dev/null)" ]; then
  echo "==> Uploads empty — re-importing products"
  EXISTING=$(wp post list --post_type=product --field=ID 2>/dev/null | tr '\r' ' ' || true)
  [ -n "$EXISTING" ] && wp post delete $EXISTING --force >/dev/null || true
  wp eval-file /opt/loomal/seed/import_products.php
fi

# ---- 6. Start Apache ------------------------------------------------------
exec "$@"
