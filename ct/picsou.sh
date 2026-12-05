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
var_cpu="${var_cpu:-4}"
var_ram="${var_ram:-6144}"
var_disk="${var_disk:-8}"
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
    systemctl stop picsou
    msg_ok "Stopped Picsou"

    CLEAN_INSTALL=1 fetch_and_deploy_gh_release "picsou" "Cloeille/picsou-finance" "tarball"
    RUST_PROFILE="minimal" setup_rust
    NODE_VERSION="24" NODE_MODULE="bun" setup_nodejs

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
