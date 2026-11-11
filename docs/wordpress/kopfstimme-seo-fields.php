<?php
/**
 * Plugin Name: Kopfstimme – SEO-Felder per REST
 * Description: Gibt Yoast- und Rank-Math-Felder für die WordPress-REST-API frei, damit Kopfstimme sie setzen kann.
 * Version: 1.0
 * Author: Patrick Rathjen
 *
 * Installation: Datei nach wp-content/mu-plugins/ kopieren. Fertig.
 */

add_action('init', function () {
    $keys = [
        // Yoast SEO
        '_yoast_wpseo_title', '_yoast_wpseo_metadesc', '_yoast_wpseo_focuskw',
        // Rank Math
        'rank_math_title', 'rank_math_description', 'rank_math_focus_keyword',
    ];
    foreach ($keys as $key) {
        register_post_meta('post', $key, [
            'show_in_rest'  => true,
            'single'        => true,
            'type'          => 'string',
            'auth_callback' => function () { return current_user_can('edit_posts'); },
        ]);
    }
});
