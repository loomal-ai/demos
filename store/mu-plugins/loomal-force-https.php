<?php
/**
 * Plugin Name: Loomal — Force HTTPS behind a reverse proxy
 * Description: Makes WordPress generate HTTPS URLs when it's served behind
 *   Caddy / Cloudflare / nginx / ngrok — whatever terminates TLS upstream.
 *   mu-plugins load automatically, no activation needed.
 */

// 1. Trust the proxy's scheme header so is_ssl() returns true.
if (!empty($_SERVER['HTTP_X_FORWARDED_PROTO']) && $_SERVER['HTTP_X_FORWARDED_PROTO'] === 'https') {
    $_SERVER['HTTPS'] = 'on';
}

// 2. Belt-and-braces: force every home/siteurl read to https, regardless
//    of what's in wp-config or the DB.
$loomal_force_https = function ($url) {
    return preg_replace('#^http://#i', 'https://', (string) $url);
};
add_filter('option_home',    $loomal_force_https);
add_filter('option_siteurl', $loomal_force_https);
add_filter('home_url',       $loomal_force_https);
add_filter('site_url',       $loomal_force_https);
add_filter('admin_url',      $loomal_force_https);
add_filter('includes_url',   $loomal_force_https);
add_filter('content_url',    $loomal_force_https);
add_filter('plugins_url',    $loomal_force_https);
