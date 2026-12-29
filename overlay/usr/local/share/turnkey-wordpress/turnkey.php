<?php
/**
 * Plugin Name: TurnKey WordPress
 * Description: Limits failed logins by address and sends visitors to HTTPS. To turn it off, delete wp-content/mu-plugins/turnkey.php.
 */

defined( 'ABSPATH' ) || exit;

const TURNKEY_LOGIN_FAILURES = 10;
const TURNKEY_LOGIN_WINDOW   = 15 * MINUTE_IN_SECONDS;

/** Name of the counter of failed logins for the address of the visitor. */
function turnkey_login_counter(): string {
	$address = $_SERVER['REMOTE_ADDR'] ?? '';
	$packed  = @inet_pton( $address );
	if ( false !== $packed && 16 === strlen( $packed ) ) {
		$address = bin2hex( substr( $packed, 0, 8 ) ); // One IPv6 customer: /64.
	}
	// A proxy not declared with turnkey-wordpress-proxy: count its visitors
	// apart, or one of them could lock out all the others.
	$private = ! filter_var(
		$_SERVER['REMOTE_ADDR'] ?? '',
		FILTER_VALIDATE_IP,
		FILTER_FLAG_NO_PRIV_RANGE | FILTER_FLAG_NO_RES_RANGE
	);
	if ( $private && ! empty( $_SERVER['HTTP_X_FORWARDED_FOR'] ) ) {
		$hops     = explode( ',', $_SERVER['HTTP_X_FORWARDED_FOR'] );
		$address .= '|' . trim( end( $hops ) );
	}
	return 'turnkey_login_' . md5( $address );
}

function turnkey_login_locked(): bool {
	return (int) get_transient( turnkey_login_counter() ) >= TURNKEY_LOGIN_FAILURES;
}

function turnkey_login_failed(): void {
	if ( turnkey_login_locked() ) {
		return; // Attempts during the lock do not make it longer.
	}
	$name     = turnkey_login_counter();
	$failures = (int) get_transient( $name ) + 1;
	set_transient( $name, $failures, TURNKEY_LOGIN_WINDOW );
	if ( $failures >= TURNKEY_LOGIN_FAILURES ) {
		error_log( 'WordPress: too many failed logins from ' . ( $_SERVER['REMOTE_ADDR'] ?? '-' ) );
	}
}
add_action( 'wp_login_failed', 'turnkey_login_failed' );
add_action( 'application_password_failed_authentication', 'turnkey_login_failed' );

// After all the other checks: a right password does not help during the lock.
add_filter(
	'authenticate',
	function ( $user, $username = '' ) {
		if ( '' !== (string) $username && turnkey_login_locked() ) {
			return new WP_Error( 'turnkey_login_locked', 'Too many failed logins: try again in 15 minutes.' );
		}
		return $user;
	},
	1000,
	2
);

// Pages asked over HTTP go to HTTPS when that is the address of the site. A
// proxy that already receives the visitor over HTTPS is left alone.
add_action(
	'template_redirect',
	function () {
		$home = wp_parse_url( home_url() );
		if ( is_ssl() || 'https' !== ( $home['scheme'] ?? '' )
			|| 'https' === strtolower( $_SERVER['HTTP_X_FORWARDED_PROTO'] ?? '' )
			|| ! in_array( $_SERVER['REQUEST_METHOD'] ?? '', array( 'GET', 'HEAD' ), true ) ) {
			return;
		}
		$port = isset( $home['port'] ) ? ':' . $home['port'] : '';
		wp_redirect( 'https://' . $home['host'] . $port . ( $_SERVER['REQUEST_URI'] ?? '/' ), 301 );
		exit;
	},
	0
);
