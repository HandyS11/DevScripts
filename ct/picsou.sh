#!/usr/bin/env bash
_CS_DEFAULT_URL="https://raw.githubusercontent.com/community-scripts/DevScripts/main"
_cs_boot="${COMMUNITY_SCRIPTS_CORE_DIR:-$(dirname "${BASH_SOURCE[0]}")/../../core}/core/build.func"
source "$_cs_boot" 2>/dev/null || source <(curl -fsSL "${COMMUNITY_SCRIPTS_CORE_URL:-https://raw.githubusercontent.com/community-scripts/core/main}/core/build.func")

# Copyright (c) 2021-2026 community-scripts ORG
# Author: HandyS11
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/Cloeille/picsou-finance

APP="Picsou"
var_tags="${var_tags:-finance;budget}"
var_cpu="${var_cpu:-2}"
var_ram="${var_ram:-5120}"
var_disk="${var_disk:-10}"
var_os="${var_os:-debian}"
var_version="${var_version:-13}"
#var_arm64="${var_arm64:-no}" # unset = ask the user; set yes/no only when verified
var_unprivileged="${var_unprivileged:-1}"

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  check_container_storage
  check_container_resources

  if [[ ! -d /opt/picsou ]]; then
    msg_error "No ${APP} Installation Found!"
    exit
  fi

  if check_for_gh_release "picsou" "Cloeille/picsou-finance"; then
    msg_info "Stopping Picsou"
    systemctl stop picsou 'picsou-*-auth.service'
    msg_ok "Stopped Picsou"

    CLEAN_INSTALL=1 fetch_and_deploy_gh_release "picsou" "Cloeille/picsou-finance" "tarball"
    RUST_PROFILE="minimal" setup_rust
    NODE_VERSION="24" NODE_MODULE="bun" setup_nodejs
    PYTHON_VERSION="3.12" setup_uv

    if ! dpkg -s firefox tigervnc-standalone-server &>/dev/null; then
      download_gpg_key "https://packages.mozilla.org/apt/repo-signing-key.gpg" "/etc/apt/keyrings/packages.mozilla.org.gpg"
      verify_gpg_fingerprint "/etc/apt/keyrings/packages.mozilla.org.gpg" "35BAA0B33E9EB396F59CA838C0BA5CE6DC6315A3"
      setup_deb822_repo "mozilla" "/etc/apt/keyrings/packages.mozilla.org.gpg" "https://packages.mozilla.org/apt" "mozilla" "main"
      msg_info "Installing Firefox for American Express"
      $STD apt install -y firefox tigervnc-standalone-server fonts-dejavu fonts-liberation
      msg_ok "Installed Firefox for American Express"
    fi

    msg_info "Building Picsou"
    cd /opt/picsou/frontend
    $STD bun install --frozen-lockfile
    $STD bun run build
    cd /opt/picsou/backend-rs
    CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16 $STD cargo build --release --locked --bin picsou
    cp target/release/picsou /opt/picsou/picsou
    rm -rf /opt/picsou/backend-rs/target /opt/picsou/frontend/node_modules
    sed -i "s/^APP_VERSION=.*/APP_VERSION=$(cat ~/.picsou)/" /opt/picsou_data/.env
    msg_ok "Built Picsou"

    msg_info "Updating Bank Sidecars"
    $STD uv venv --clear --python 3.12 /opt/picsou-sidecars/chromium
    $STD uv venv --clear --python 3.12 /opt/picsou-sidecars/camoufox
    $STD uv venv --clear --python 3.12 /opt/picsou-sidecars/python
    $STD uv pip install --python /opt/picsou-sidecars/chromium/bin/python -r /opt/picsou/services/base/requirements.txt -r /opt/picsou/services/base/requirements-chromium.txt
    $STD uv pip install --python /opt/picsou-sidecars/camoufox/bin/python -r /opt/picsou/services/base/requirements.txt -r /opt/picsou/services/base/targets/camoufox/requirements.txt
    $STD uv pip install --python /opt/picsou-sidecars/python/bin/python -r /opt/picsou/services/base/requirements.txt -r /opt/picsou/services/amex-auth/requirements.txt
    PLAYWRIGHT_BROWSERS_PATH=/opt/picsou-sidecars/ms-playwright $STD /opt/picsou-sidecars/chromium/bin/playwright install --with-deps --only-shell chromium
    $STD /opt/picsou-sidecars/camoufox/bin/playwright install-deps firefox
    XDG_CACHE_HOME=/opt/picsou-sidecars/cache $STD /opt/picsou-sidecars/camoufox/bin/python /opt/picsou/services/base/pin_camoufox.py
    mkdir -p /etc/firefox/policies /opt/picsou_data/amex-profiles
    cp /opt/picsou/services/amex-auth/firefox-policies.json /etc/firefox/policies/policies.json
    new_sidecars=()
    native=$(sed -n '/^pub const NATIVE_SIDECAR_SERVICES/,/^];/s/^ *"\(.*\)",$/\1/p' /opt/picsou/backend-rs/src/config.rs)
    while IFS=$'\t' read -r name var _ url; do
      [[ -f /opt/picsou/services/${name}/Dockerfile ]] || continue
      base=$(sed -n 's/^ARG SIDECAR_BASE=picsou-sidecar-//p' /opt/picsou/services/${name}/Dockerfile)
      grep -qx "$name" <<<"$native" && continue
      launcher=""
      [[ "$base" == "camoufox" ]] && launcher="/bin/sh /opt/picsou/services/base/entrypoint.sh "
      [[ -f /etc/systemd/system/picsou-${name}.service ]] || new_sidecars+=("picsou-${name}.service")
      cat <<EOF >/etc/systemd/system/picsou-${name}.service
[Unit]
Description=Picsou ${name} sidecar
After=network.target

[Service]
Type=simple
WorkingDirectory=/opt/picsou/services/${name}
EnvironmentFile=/opt/picsou_data/.env
Environment=PYTHONPATH=/opt/picsou/services/base
Environment=PICSOU_SIDECAR_BASE=sidecar-${base}
Environment=PLAYWRIGHT_BROWSERS_PATH=/opt/picsou-sidecars/ms-playwright
Environment=XDG_CACHE_HOME=/opt/picsou-sidecars/cache
Environment=REVOLUT_PROFILES_DIR=/opt/picsou_data/revolut-profiles
Environment=AMEX_PROFILES_DIR=/opt/picsou_data/amex-profiles
Environment=XVFB_DISPLAY=:${url##*:}
Environment=XVFB_SCREEN=$(sed -n 's/.*XVFB_SCREEN=\([0-9x]*\).*/\1/p' /opt/picsou/services/${name}/Dockerfile)
ExecStart=${launcher}/opt/picsou-sidecars/${base}/bin/uvicorn main:app --host 127.0.0.1 --port ${url##*:} --timeout-keep-alive 65
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
      sed -i "/^${var}=/d" /opt/picsou_data/.env
      cat <<EOF >>/opt/picsou_data/.env
${var}=http://127.0.0.1:${url##*:}
EOF
    done </opt/picsou/backend-rs/src/sidecars.tsv
    systemctl daemon-reload
    if ((${#new_sidecars[@]})); then
      systemctl enable -q "${new_sidecars[@]}"
    fi
    for unit in /etc/systemd/system/picsou-*-auth.service; do
      if systemctl is-enabled -q "${unit##*/}"; then
        systemctl start "${unit##*/}"
      fi
    done
    msg_ok "Updated Bank Sidecars"

    msg_info "Starting Picsou"
    systemctl start picsou
    msg_ok "Started Picsou"
    msg_ok "Updated successfully!"
  fi
  exit
}

start
build_container
description

msg_ok "Completed Successfully!\n"
echo -e "${CREATING}${GN}${APP} setup has been successfully initialized!${CL}"
echo -e "${INFO}${YW}Access it using the following URL:${CL}"
echo -e "${GATEWAY}${BGN}http://${IP}:8080${CL}"
