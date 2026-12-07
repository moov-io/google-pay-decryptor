#!/usr/bin/env bash
# Generate an elliptic-curve key pair for Google Pay key registration.
# See: https://developers.google.com/pay/api/web/guides/resources/payment-data-cryptography#using-openssl
#
# Usage:
#   ./key_generation/generate_key.sh [output_dir] [name]
#
# output_dir defaults to "keys".
# If you omit name, the script writes key.pem, publicKey.txt, pk8.pem, and
# publicKey.txt.sha256.txt.
# If you set name, the script writes <name>.pem, <name>_publicKey.txt,
# <name>_pk8.pem, and <name>_publicKey.txt.sha256.txt.
#
# pk8.pem and <name>_pk8.pem contain a base64-encoded PKCS #8 DER private key,
# not PEM.
#
# The script does not delete or overwrite existing keys.
# Prerequisites: openssl, xxd

set -euo pipefail

usage() {
  cat <<'EOF'
Usage: ./key_generation/generate_key.sh [output_dir] [name]

output_dir  Directory for the key files. Default: keys
name        Optional file name prefix. If omitted, the standard file names are
            used: key.pem, publicKey.txt, pk8.pem, publicKey.txt.sha256.txt

The script does not delete or overwrite existing files.
Prerequisites: openssl and xxd
EOF
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

if [[ "$#" -gt 2 ]]; then
  usage >&2
  exit 2
fi

require_cmd() {
  local cmd="$1"
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "error: ${cmd} is required but was not found in PATH." >&2
    echo "Install openssl and xxd, then run this script again." >&2
    exit 1
  fi
}

require_cmd openssl
require_cmd xxd

OUTPUT_DIR="${1:-keys}"
NAME="${2:-}"

if [[ -n "$NAME" ]]; then
  KEY_PEM="${OUTPUT_DIR}/${NAME}.pem"
  PUBLIC_TXT="${OUTPUT_DIR}/${NAME}_publicKey.txt"
  PK8_FILE="${OUTPUT_DIR}/${NAME}_pk8.pem"
  SHA_FILE="${OUTPUT_DIR}/${NAME}_publicKey.txt.sha256.txt"
else
  KEY_PEM="${OUTPUT_DIR}/key.pem"
  PUBLIC_TXT="${OUTPUT_DIR}/publicKey.txt"
  PK8_FILE="${OUTPUT_DIR}/pk8.pem"
  SHA_FILE="${OUTPUT_DIR}/publicKey.txt.sha256.txt"
fi

created=()
pub_pem=""
cleanup() {
  local exit_code=$?
  if [[ -n "$pub_pem" ]]; then
    rm -f "$pub_pem"
  fi
  if [[ "$exit_code" -ne 0 && "${#created[@]}" -gt 0 ]]; then
    rm -f "${created[@]}"
  fi
}
trap cleanup EXIT

mkdir -p "$OUTPUT_DIR"

for f in "$KEY_PEM" "$PUBLIC_TXT" "$PK8_FILE" "$SHA_FILE"; do
  if [[ -e "$f" ]]; then
    echo "error: ${f} already exists." >&2
    echo "This script does not overwrite or delete keys." >&2
    echo "Pass a different output directory or name. Example: $0 ${OUTPUT_DIR} key2" >&2
    exit 1
  fi
done

openssl ecparam -name prime256v1 -genkey -noout -out "$KEY_PEM"
created+=("$KEY_PEM")
chmod 600 "$KEY_PEM"

pub_pem="$(mktemp)"
openssl ec -in "$KEY_PEM" -pubout -out "$pub_pem" >/dev/null 2>&1
echo "Public key details:"
openssl ec -pubin -in "$pub_pem" -text -noout

openssl ec -pubin -in "$pub_pem" -text -noout 2>/dev/null \
  | grep "pub:" -A5 \
  | sed 1d \
  | xxd -r -p \
  | base64 \
  | paste -sd "\0" - \
  | tr -d '\n\r ' > "$PUBLIC_TXT"
created+=("$PUBLIC_TXT")

pub="$(cat "$PUBLIC_TXT")"
pub_chars="${#pub}"
if [[ "$pub_chars" -ne 88 ]]; then
  echo "error: public key must be 88 base64 characters (65 decoded bytes); got ${pub_chars} characters." >&2
  exit 1
fi

pub_bytes="$(printf '%s' "$pub" | openssl base64 -d -A | wc -c)"
pub_bytes="${pub_bytes//[[:space:]]/}"
if [[ "$pub_bytes" -ne 65 ]]; then
  echo "error: public key must decode to 65 bytes; got ${pub_bytes} bytes." >&2
  exit 1
fi

echo "Public key:"
od -bc "$PUBLIC_TXT"
echo "Public key length: ${pub_chars} base64 characters (${pub_bytes} bytes)"

openssl pkcs8 -topk8 -inform PEM -outform DER -in "$KEY_PEM" -nocrypt \
  | base64 \
  | paste -sd "\0" - \
  | tr -d '\n\r ' > "$PK8_FILE"
created+=("$PK8_FILE")
chmod 600 "$PK8_FILE"

echo "Wrote a base64-encoded PKCS #8 DER private key (not PEM) to ${PK8_FILE}."

openssl dgst -sha256 < "$PUBLIC_TXT" > "$SHA_FILE"
created+=("$SHA_FILE")
chmod 644 "$PUBLIC_TXT" "$SHA_FILE"

echo "SHA-256 checksum of the public key:"
cat "$SHA_FILE"
echo "When you read the checksum to Google, omit prefixes such as (stdin)=."

echo "Keys written successfully:"
echo "  ${KEY_PEM}"
echo "  ${PUBLIC_TXT}"
echo "  ${PK8_FILE}"
echo "  ${SHA_FILE}"

trap - EXIT
rm -f "$pub_pem"
