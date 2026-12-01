#!/usr/bin/env bash
# Installs WordPress into $WP_PATH and activates Plugin Check (+ extras).
set -euo pipefail

WP_PATH="${WP_PATH:-/tmp/wordpress}"
echo "WP_PATH=$WP_PATH" >> "$GITHUB_ENV"

# setup-php reports success even when a tool download fails ("Could not setup
# wp-cli"), and can leave a missing or broken `wp` behind. If it doesn't run,
# fetch the phar ourselves. We take the latest stable build, same as setup-php,
# so both paths give the same WP-CLI. The checksum is same-origin: it catches
# truncated/corrupt downloads, not a compromised upstream (setup-php's own
# install trusts the same source).
if ! probe_output=$(wp --info 2>&1); then
  echo "::warning::WP-CLI missing or broken after setup-php; downloading it directly (probe output below)."
  printf '%s\n' "${probe_output:-<no output>}"
  WP_CLI_DIR="${RUNNER_TEMP:-/tmp}/wp-cli"
  # Official stable build (https://make.wordpress.org/cli/handbook/guides/installing/).
  WP_CLI_URL="https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar"
  mkdir -p "$WP_CLI_DIR"
  # The phar and .sha512 are separate CDN objects and can briefly disagree
  # after a release, so retry the download+verify pair rather than fail once.
  verified=false
  for attempt in 1 2 3 4; do
    if curl -fsSL --retry 3 --retry-connrefused -o "$WP_CLI_DIR/wp-cli.phar" "$WP_CLI_URL" &&
       curl -fsSL --retry 3 --retry-connrefused -o "$WP_CLI_DIR/wp-cli.phar.sha512" "$WP_CLI_URL.sha512"; then
      # First field only, in case the file ever becomes "<hash>  wp-cli.phar".
      read -r expected_sha _ < "$WP_CLI_DIR/wp-cli.phar.sha512"
      if echo "$expected_sha  $WP_CLI_DIR/wp-cli.phar" | sha512sum -c -; then
        verified=true
        break
      fi
    fi
    echo "WP-CLI download/verify attempt $attempt failed."
    if [ "$attempt" -lt 4 ]; then sleep $((attempt * 15)); fi
  done
  if [ "$verified" != true ]; then
    echo "::error::Could not download a verified WP-CLI phar from $WP_CLI_URL."
    exit 1
  fi
  mv "$WP_CLI_DIR/wp-cli.phar" "$WP_CLI_DIR/wp"
  chmod +x "$WP_CLI_DIR/wp"
  export PATH="$WP_CLI_DIR:$PATH"
  echo "$WP_CLI_DIR" >> "$GITHUB_PATH"
fi
wp --info

wp core download --version="${WP_VERSION:-latest}" --path="$WP_PATH"

wp config create --path="$WP_PATH" \
  --dbname=wordpress_test --dbuser=root --dbpass=root --dbhost=127.0.0.1

wp core install --path="$WP_PATH" \
  --url=localhost --title=Test \
  --admin_user=admin --admin_password=admin \
  --admin_email=test@example.com --skip-email

# Word-splitting on EXTRA_PLUGINS is intentional (space-separated slugs).
# shellcheck disable=SC2086
wp plugin install plugin-check ${EXTRA_PLUGINS:-} --activate --path="$WP_PATH"
