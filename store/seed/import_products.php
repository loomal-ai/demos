<?php
// Imports products from /seed/products.json into WooCommerce,
// side-loading a featured image for each.

require_once ABSPATH . 'wp-admin/includes/media.php';
require_once ABSPATH . 'wp-admin/includes/file.php';
require_once ABSPATH . 'wp-admin/includes/image.php';

$json = file_get_contents('/seed/products.json');
if ($json === false) {
    WP_CLI::error('Could not read /seed/products.json');
}

$items = json_decode($json, true);
if (!is_array($items)) {
    WP_CLI::error('products.json is not a JSON array');
}

function loomal_attach_image_from_url($url, $product_id, $filename_hint) {
    $tmp = download_url($url, 30);
    if (is_wp_error($tmp)) {
        WP_CLI::warning("Could not download image: " . $tmp->get_error_message());
        return 0;
    }

    $file = [
        'name'     => $filename_hint . '.png',
        'tmp_name' => $tmp,
    ];

    $attachment_id = media_handle_sideload($file, $product_id);
    if (is_wp_error($attachment_id)) {
        @unlink($tmp);
        WP_CLI::warning("Could not attach image: " . $attachment_id->get_error_message());
        return 0;
    }
    return (int) $attachment_id;
}

foreach ($items as $item) {
    $product = new WC_Product_Simple();
    $product->set_name($item['name']);
    $product->set_status('publish');
    $product->set_catalog_visibility('visible');
    $product->set_regular_price($item['price']);
    $product->set_sku($item['sku']);
    $product->set_short_description($item['short']);
    $product->set_description($item['description']);
    $product->set_manage_stock(true);
    $product->set_stock_quantity((int) $item['stock']);
    $product->set_stock_status('instock');
    $product->set_weight('0.5');
    $id = $product->save();
    WP_CLI::log("Created product #{$id}: {$item['name']}");

    if (!empty($item['image'])) {
        $slug = strtolower(preg_replace('/[^a-z0-9]+/i', '-', $item['name']));
        $attachment_id = loomal_attach_image_from_url($item['image'], $id, $slug);
        if ($attachment_id) {
            set_post_thumbnail($id, $attachment_id);
            WP_CLI::log("  ↳ attached featured image (#{$attachment_id})");
        }
    }
}

WP_CLI::success('Imported ' . count($items) . ' products.');
