FROM wordpress:latest

RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends unzip; \
    rm -rf /var/lib/apt/lists/*; \
    PLUG=/usr/src/wordpress/wp-content/plugins; \
    THEME=/usr/src/wordpress/wp-content/themes; \
    curl -fsSL https://downloads.wordpress.org/plugin/woocommerce.10.7.0.zip -o /tmp/wc.zip && unzip -q /tmp/wc.zip -d "$PLUG" && rm /tmp/wc.zip; \
    curl -fsSL https://downloads.wordpress.org/plugin/woocommerce-gateway-stripe.10.5.3.zip -o /tmp/stripe.zip && unzip -q /tmp/stripe.zip -d "$PLUG" && rm /tmp/stripe.zip; \
    curl -fsSL https://downloads.wordpress.org/plugin/wp-mail-smtp.zip -o /tmp/smtp.zip && unzip -q /tmp/smtp.zip -d "$PLUG" && rm /tmp/smtp.zip; \
    curl -fsSL https://downloads.wordpress.org/theme/storefront.zip -o /tmp/sf.zip && unzip -q /tmp/sf.zip -d "$THEME" && rm /tmp/sf.zip

# Permanent HTTPS-behind-proxy fix, baked into the image so it's always there.
COPY mu-plugins/ /usr/src/wordpress/wp-content/mu-plugins/
