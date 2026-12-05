#!/usr/bin/env bash

# Copyright (c) 2021-2026 community-scripts ORG
# Author: HandyS11
# License: MIT | https://github.com/community-scripts/DevScripts/raw/main/LICENSE
# Source: https://github.com/Cloeille/picsou-finance

source /dev/stdin <<<"$FUNCTIONS_FILE_PATH"
color
verb_ip6
catch_errors
setting_up_container
network_check
update_os

msg_info "Installing Dependencies"
$STD apt install -y build-essential
msg_ok "Installed Dependencies"

PG_VERSION="16" setup_postgresql
PG_DB_NAME="picsou" PG_DB_USER="picsou" setup_postgresql_db
RUST_PROFILE="minimal" setup_rust
NODE_VERSION="24" NODE_MODULE="bun" setup_nodejs
fetch_and_deploy_gh_release "picsou" "Cloeille/picsou-finance" "tarball"

msg_info "Building Picsou"
cd /opt/picsou/frontend
$STD bun install --frozen-lockfile
$STD bun run build
cd /opt/picsou/backend-rs
CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16 $STD cargo build --release --locked --bin picsou
cp target/release/picsou /opt/picsou/picsou
rm -rf /opt/picsou/backend-rs/target /opt/picsou/frontend/node_modules
msg_ok "Built Picsou"

msg_info "Configuring Picsou"
mkdir -p /opt/picsou_data/keys
cat <<EOF >/opt/picsou_data/.env
SPRING_PROFILES_ACTIVE=prod
SPRING_DATASOURCE_URL=jdbc:postgresql://127.0.0.1:5432/picsou
SPRING_DATASOURCE_USERNAME=picsou
SPRING_DATASOURCE_PASSWORD=${PG_DB_PASS}
PICSOU_SECRETS_DIR=/opt/picsou_data/.secrets
ENABLEBANKING_PRIVATE_KEY_PATH=/opt/picsou_data/keys/enablebanking-private.pem
SPA_LOCATION=/opt/picsou/frontend/dist
APP_NATIVE_SIDECARS=true
APP_STARTUP_SYNC_ENABLED=false
APP_VERSION=$(cat ~/.picsou)
EOF
chmod 600 /opt/picsou_data/.env
msg_ok "Configured Picsou"

msg_info "Creating Service"
cat <<EOF >/etc/systemd/system/picsou.service
[Unit]
Description=Picsou
After=network.target postgresql.service
Requires=postgresql.service

[Service]
Type=simple
WorkingDirectory=/opt/picsou_data
EnvironmentFile=/opt/picsou_data/.env
ExecStart=/opt/picsou/picsou
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
systemctl enable -q --now picsou
msg_ok "Created Service"

motd_ssh
customize
cleanup_lxc
