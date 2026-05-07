# Single-container WordPress + MariaDB for Cloud Run.
# Mirrors the local docker-compose setup — no Cloud SQL, no external deps.
# DB state is ephemeral (resets whenever Cloud Run recycles the container);
# that's fine for this demo by design.

FROM wordpress:latest

# MariaDB + tools
RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
      curl ca-certificates less mariadb-server mariadb-client unzip; \
    rm -rf /var/lib/apt/lists/*; \
    curl -fsSL https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar \
      -o /usr/local/bin/wp; \
    chmod +x /usr/local/bin/wp; \
    mkdir -p /var/run/mysqld; \
    chown -R mysql:mysql /var/run/mysqld /var/lib/mysql

# Bake plugins + theme by downloading zips from wordpress.org (we can't use
# `wp plugin install` at build time — wp-cli needs a wp-config.php).
RUN set -eux; \
    PLUG=/usr/src/wordpress/wp-content/plugins; \
    THEME=/usr/src/wordpress/wp-content/themes; \
    curl -fsSL https://downloads.wordpress.org/plugin/woocommerce.10.7.0.zip -o /tmp/wc.zip && unzip -q /tmp/wc.zip -d "$PLUG" && rm /tmp/wc.zip; \
    curl -fsSL https://downloads.wordpress.org/plugin/woocommerce-gateway-stripe.10.5.3.zip -o /tmp/stripe.zip && unzip -q /tmp/stripe.zip -d "$PLUG" && rm /tmp/stripe.zip; \
    curl -fsSL https://downloads.wordpress.org/plugin/wp-mail-smtp.zip -o /tmp/smtp.zip && unzip -q /tmp/smtp.zip -d "$PLUG" && rm /tmp/smtp.zip; \
    curl -fsSL https://downloads.wordpress.org/theme/storefront.zip -o /tmp/sf.zip && unzip -q /tmp/sf.zip -d "$THEME" && rm /tmp/sf.zip

# Build context is store/, so paths are relative to that.
COPY seed/ /opt/loomal/seed/
COPY cloud-run/entrypoint.sh /opt/loomal/entrypoint.sh
RUN chmod +x /opt/loomal/entrypoint.sh

ENTRYPOINT ["/opt/loomal/entrypoint.sh"]
CMD ["apache2-foreground"]
