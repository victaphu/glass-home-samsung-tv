#!/usr/bin/env bash
# Generates the Samsung author + distributor certificates for Glass Home and
# registers them with the tizen CLI. Run this yourself (interactive Samsung
# login opens in your browser):   bash scripts/make-cert.sh <country-code>
set -eu
COUNTRY="${1:-}"
case "$COUNTRY" in
  [A-Za-z][A-Za-z]) ;;
  *) echo "Usage: bash scripts/make-cert.sh <2-letter country code>, for example: bash scripts/make-cert.sh US" >&2; exit 64 ;;
esac
root=$(cd "$(dirname "$0")/.." && pwd)
[ -f "$root/scripts/tizen-env.sh" ] || { echo "Copy scripts/tizen-env.example.sh to scripts/tizen-env.sh and fill it in first." >&2; exit 64; }
. "$root/scripts/tizen-env.sh"
command -v node  >/dev/null || { echo "node is not on PATH; see docs/INSTALL.md, step 3." >&2; exit 69; }
command -v tizen >/dev/null || { echo "The Tizen CLI is not on PATH; see docs/INSTALL.md, step 2." >&2; exit 69; }

[ -n "${DUID:-}" ] || { echo "DUID not set in scripts/tizen-env.sh"; exit 1; }

# The certificate password lives outside the repo. Make one on first run; the
# same file is reused on later runs so updates keep the same password.
PWFILE="$HOME/.glass-home-secrets/cert-password.env"
if [ ! -f "$PWFILE" ]; then
  # A new password can't open a certificate that was made with the old one.
  for cert in author distributor; do
    [ ! -f "$CERT_DIR/$cert.p12" ] || { echo "$CERT_DIR/$cert.p12 exists, but its password file $PWFILE is missing. Restore that file from your backup, or move the certificates out of $CERT_DIR to start over (a TV that already has the app will need it uninstalled first)." >&2; exit 1; }
  done
  command -v openssl >/dev/null || { echo "Need openssl to create $PWFILE, or make it yourself first."; exit 1; }
  echo "==> No $PWFILE yet; generating one…"
  mkdir -p "$HOME/.glass-home-secrets" && chmod 700 "$HOME/.glass-home-secrets"
  ( umask 077
    printf 'TIZEN_CERTIFICATE_PASSWORD=%sAa1\n' \
      "$(openssl rand -base64 30 | tr -dc 'A-Za-z0-9' | cut -c1-20)" > "$PWFILE" )
fi

echo "==> 1/4 Author certificate (a Samsung sign-in will open in your browser; log in, then come back)…"
# The certificate tool never overwrites, so keep any certificate already there.
if [ -f "$CERT_DIR/author.p12" ]; then
  echo "    Already there; keeping it."
else
  node "$CERTCLI" generate-samsung-author \
    --profile-name "$PROFILE" --identity "Glass Home" \
    --country "$COUNTRY" --password-file "$PWFILE"
fi

echo "==> 2/4 Distributor certificate for DUID $DUID …"
if [ -f "$CERT_DIR/distributor.p12" ]; then
  echo "    Already there; keeping it. (New TV or expired? Move distributor.* out of $CERT_DIR first.)"
else
  node "$CERTCLI" generate-samsung-distributor \
    --profile-name "$PROFILE" --duid-list "$DUID" \
    --privilege Public --password-file "$PWFILE"
fi

echo "==> 3/4 Registering the certificates with the tizen CLI …"
cp "$CA_DIR/vd_tizen_dev_public2.crt" "$CERT_DIR/"
PW="$(sed -n 's/^TIZEN_CERTIFICATE_PASSWORD=//p' "$PWFILE")"
tizen security-profiles add -n "$PROFILE" -A \
  -a "$CERT_DIR/author.p12" -p "$PW" \
  -d "$CERT_DIR/distributor.p12" -dp "$PW" \
  -dc "$CERT_DIR/vd_tizen_dev_public2.crt"
unset PW
tizen cli-config "profiles.path=$TIZEN_DATA/profile/profiles.xml"

echo "==> 4/4 Done. Active profiles:"
tizen security-profiles list || true
echo "CERT-OK"
