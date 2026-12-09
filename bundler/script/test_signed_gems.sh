#!/bin/bash

# Test installing and updating signed gems with Bundler using the
# HighSecurity trust policy, in RSA and ML-DSA cases, over the HTTPS gem
# server.
# https://guides.rubygems.org/security/
set -eu -o pipefail

usage() {
    echo "Usage: $(basename "${0}") [OPTIONS]"
    echo "  -s, --pqc-single   PQC single cert mode"
    exit 1
}

PQC_SINGLE=false

while [[ "${#}" -gt 0 ]]; do
    case "${1}" in
        -s|--pqc-single)
            PQC_SINGLE=true
            shift
            ;;
        -h|--help)
            usage
            ;;
        *)
            echo "Unknown option: ${1}"
            usage
            ;;
    esac
done

TOP_DIR="$(cd "$(dirname "${0}")/.." && pwd)"
SSL_DIR="$(cd "${TOP_DIR}/../rubygems/client/ssl" && pwd)"
PORT_HTTPS=18443
PORT_HTTPS_NON_PQC=18444
RUBYGEMS_TOP_DIR="${HOME}/git/ruby/rubygems"
# Use ruby/rubygems which supports ML-DSA signed gems both for the `gem cert`
# command and for the Bundler signature verification (Gem::Security).
GEM="ruby -I${RUBYGEMS_TOP_DIR}/lib ${RUBYGEMS_TOP_DIR}/exe/gem"
BUNDLE="${RUBYGEMS_TOP_DIR}/bin/bundle"

# Select the TLS CA certificate for the server connection. In PQC single mode
# port 18443 serves an ML-DSA-65 certificate, otherwise an RSA certificate.
if [[ "${PQC_SINGLE}" = true ]]; then
    SSL_CA_CERT="${SSL_DIR}/mldsa65-1.crt"
else
    SSL_CA_CERT="${SSL_DIR}/rsa-1.crt"
fi

set -x

# Install and update one signed gem with the HighSecurity trust policy
# using Bundler.
# Usage: test_signed_gem SIGNING_CERT GEM_NAME
test_signed_gem() {
    local cert="${1}"
    local name="${2}"

    rm -rf "${TOP_DIR}/tmp"
    mkdir -p "${TOP_DIR}/tmp"

    ${GEM} cert --add "${cert}"
    ${GEM} cert --list

    pushd "${TOP_DIR}/tmp"

    # FIXME: The `bundle config set ssl_ca_cert` command doesn't work.
    # https://bundler.io/man/bundle-config.1.html - ssl_ca_cert
    ${BUNDLE} config set --local ssl_ca_cert "${SSL_CA_CERT}"
    ${BUNDLE} config set --local \
        mirror.https://localhost:${PORT_HTTPS_NON_PQC} \
        https://localhost:${PORT_HTTPS}
    ${BUNDLE} config set --local path vendor/bundle
    # Apply the HighSecurity trust policy to both `install` and `update`.
    # `bundle update` has no `--trust-policy` option, so set it via config.
    ${BUNDLE} config set --local trust_policy HighSecurity
    ${BUNDLE} config list

    # Install version 0.1.0.
    cat > Gemfile << EOF
source 'https://localhost:${PORT_HTTPS_NON_PQC}'

gem "${name}", "0.1.0"
EOF
    ${BUNDLE} install
    ${BUNDLE} list
    ${BUNDLE} info "${name}"
    ${BUNDLE} list | grep "${name} (0.1.0)"

    # Update to version 0.1.1.
    cat > Gemfile << EOF
source 'https://localhost:${PORT_HTTPS_NON_PQC}'

gem "${name}"
EOF
    ${BUNDLE} update --all
    ${BUNDLE} list
    ${BUNDLE} info "${name}"
    ${BUNDLE} list | grep "${name} (0.1.1)"

    popd

    ${GEM} cert --remove jaruga
}

# Install RSA signed gem
test_signed_gem "${SSL_DIR}/gem-public_cert_rsa.pem" hello-non-pqc-sign

# Install ML-DSA signed gem
test_signed_gem "${SSL_DIR}/gem-public_cert_mldsa.pem" hello-pqc-sign

${GEM} cert --list

echo "OK: All tests passed."
