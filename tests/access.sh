#!/bin/bash
# Failed login limit, redirect to HTTPS and reverse proxy setting.
set -euo pipefail

password=${TKL_TEST_APP_PASS:?}
base=https://localhost
curl_args=(-ksS --resolve localhost:443:127.0.0.1)

login() { # address of the visitor, password; prints the HTTP code
    curl "${curl_args[@]}" -o /dev/null -w '%{http_code}' \
        -H "X-Forwarded-For: $1" -b wordpress_test_cookie=WP%20Cookie%20check \
        --data-urlencode log=admin --data-urlencode "pwd=$2" $base/wp-login.php
}
cleanup() {
    turnkey-wordpress-proxy --off
    turnkey-wp transient delete --all >/dev/null
}
trap cleanup EXIT

test "$(login 203.0.113.7 "$password")" = 302
for _ in $(seq 10); do test "$(login 203.0.113.7 wrong)" = 200; done
test "$(login 203.0.113.7 "$password")" = 200
test "$(login 203.0.113.8 "$password")" = 302
xml="<?xml version=\"1.0\"?><methodCall><methodName>wp.getUsersBlogs</methodName><params><param><value>admin</value></param><param><value><![CDATA[$password]]></value></param></params></methodCall>"
curl "${curl_args[@]}" -H 'X-Forwarded-For: 203.0.113.7' -d "$xml" \
    $base/xmlrpc.php | grep -q faultCode
curl "${curl_args[@]}" -H 'X-Forwarded-For: 203.0.113.8' -d "$xml" \
    $base/xmlrpc.php | grep -q isAdmin

redirect() { curl -sS -o /dev/null -w '%{http_code} %{redirect_url}' "$@"; }
test "$(redirect 'http://localhost/?s=a')" = '301 https://localhost/?s=a'
test "$(curl "${curl_args[@]}" -o /dev/null -w '%{http_code}' $base/)" = 200
test "$(redirect -A Mozilla/5.0 http://127.0.0.1/wp-cron.php)" = '200 '

# A proxy that takes HTTPS and speaks HTTP to the appliance: nothing is
# believed until it is declared, then the login page opens without a loop.
https=(-H 'X-Forwarded-Proto: https' -H 'X-Forwarded-For: 203.0.113.9')
test "$(redirect "${https[@]}" http://localhost/wp-login.php)" = \
    '302 https://localhost/wp-login.php'
turnkey-wordpress-proxy 127.0.0.1 ::1
sleep 1
test "$(redirect "${https[@]}" http://localhost/wp-login.php)" = '200 '
test "$(redirect "${https[@]}" http://localhost/)" = '200 '
grep -q '203.0.113.9 .*wp-login.php' /var/log/apache2/*access.log
! turnkey-wordpress-proxy not-an-address
echo 'login limit, HTTPS redirect and reverse proxy: PASS'
