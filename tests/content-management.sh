#!/bin/bash
# Extensions and translations must install and update as the web server does it,
# before and after a run of the core update command.
set -euo pipefail

content=/var/www/wordpress/wp-content
error_log=/var/log/apache2/error.log

check() {
    turnkey-wp plugin install classic-editor --version=1.6.3 --force --activate
    turnkey-wp plugin update classic-editor
    test "$(turnkey-wp plugin get classic-editor --field=version)" != 1.6.3
    turnkey-wp theme install twentytwentyfour --version=1.2 --force
    turnkey-wp theme update twentytwentyfour
    test "$(turnkey-wp theme get twentytwentyfour --field=version)" != 1.2
    turnkey-wp language core install it_IT
    turnkey-wp language core uninstall it_IT
    turnkey-wp plugin uninstall classic-editor --deactivate
}

test "$(stat -c '%U:%G %a' "$content")" = 'www-data:www-data 755'
check
turnkey-wordpress-update --minor
check
test "$(stat -c '%U:%G %a' "$content")" = 'www-data:www-data 755'
test -z "$(find "$content" ! -user www-data -print -quit)"

# Settings must be read before WordPress starts, or they have no effect there.
turnkey-wp eval '
exit(WP_CACHE && DISABLE_WP_CRON && DISALLOW_FILE_EDIT
    && ! user_can(1, "edit_plugins") && user_can(1, "install_plugins")
    && user_can(1, "update_plugins") ? 0 : 1);'
before=$(grep -c 'already defined' "$error_log" || true)
curl -kfsS -o /dev/null --resolve localhost:443:127.0.0.1 https://localhost/
test "$(grep -c 'already defined' "$error_log" || true)" = "$before"

# The stricter model stops extension changes, survives an update, and goes back.
tkl-set-wordpress-perms --harden
! turnkey-wp plugin install classic-editor
turnkey-wordpress-update --minor
test "$(stat -c '%U' "$content/plugins")" = root
runuser -u www-data -- test -w "$content/uploads"
runuser -u www-data -- test ! -w "$content/plugins"
tkl-set-wordpress-perms --semi-harden
runuser -u www-data -- test -w "$content/plugins"

test -f /etc/cron.d/turnkey-wordpress-update
echo 'extension, theme and translation management: PASS'
