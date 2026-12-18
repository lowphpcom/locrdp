#!/usr/bin/env bash
set -Eeuo pipefail

# This installer is intentionally separate from locrdp-eturnal-setup.sh.
# It installs an unmetered, user-owned TURN server and binds it to one locrdp account.

API_BASE_URL="${LOCRDP_API_BASE_URL:-https://api.locrdp.cn}"
LOGIN_URL="${API_BASE_URL%/}/login"
AUTHORIZE_URL="${API_BASE_URL%/}/self-hosted-turn/authorize"
REGISTER_URL="${API_BASE_URL%/}/self-hosted-turn/register"
PROFILE_URL="${API_BASE_URL%/}/user/profile"
DELETE_RELAY_URL="${API_BASE_URL%/}/user/relay"
CONFIG_FILE="/etc/eturnal.yml"
STATE_FILE="/etc/locrdp-selfhost-eturnal.state"
SYSTEMD_DROPIN_DIR="/etc/systemd/system/eturnal.service.d"
SYSTEMD_DROPIN_FILE="${SYSTEMD_DROPIN_DIR}/99-locrdp-selfhost-throughput.conf"
SYSCTL_FILE="/etc/sysctl.d/99-locrdp-selfhost-eturnal.conf"
FAIL2BAN_CONFIG_DIR="/etc/fail2ban/fail2ban.d"
FAIL2BAN_CONFIG_FILE="${FAIL2BAN_CONFIG_DIR}/locrdp.local"
FAIL2BAN_JAIL_DIR="/etc/fail2ban/jail.d"
FAIL2BAN_JAIL_FILE="${FAIL2BAN_JAIL_DIR}/locrdp-sshd.local"
ETURNAL_INSTALL_DIR="/opt/eturnal"
TURN_PORT="${TURN_PORT:-3478}"
RELAY_MIN_PORT="${RELAY_MIN_PORT:-49152}"
RELAY_MAX_PORT="${RELAY_MAX_PORT:-65535}"
REALM="${REALM:-locrdp-selfhost}"
TURN_NAME="${SELFHOST_TURN_NAME:-}"
TURN_AREA="${SELFHOST_TURN_AREA:-self}"
TURN_TTL="${TURN_CREDENTIAL_TTL:-3600}"
PUBLIC_IP="${PUBLIC_IP:-}"
ACCOUNT="${LOCRDP_ACCOUNT:-}"
PASSWORD="${LOCRDP_PASSWORD:-}"
SERVER_KEY=""
AUTH_SECRET=""
ENROLLMENT_TOKEN=""
AUTH_TOKEN=""

die() {
  echo "ERROR: $*" >&2
  exit 1
}

need_root() {
  [ "$( id -u )" -eq 0 ] || die "请使用 root 运行：sudo bash $0"
}

require_tools() {
  local tool
  for tool in curl openssl python3 git; do
    command -v "$tool" >/dev/null 2>&1 || die "缺少依赖 ${tool}。请先安装 ${tool} 后再运行。"
  done
}

require_api_tools() {
  local tool
  for tool in curl python3; do
    command -v "$tool" >/dev/null 2>&1 || die "缺少依赖 ${tool}。请先安装 ${tool} 后再运行。"
  done
}

require_debian() {
  [ -r /etc/os-release ] || die "无法识别操作系统。"
  # shellcheck disable=SC1091
  . /etc/os-release
  [ "${ID:-}" = "debian" ] || die "此自建中继脚本要求 Debian。"
}

validate_ports() {
  validate_api_url
  [[ "${TURN_PORT}" =~ ^[0-9]+$ ]] && [ "${TURN_PORT}" -ge 1 ] && [ "${TURN_PORT}" -le 65535 ] || die "TURN_PORT 无效。"
  [[ "${RELAY_MIN_PORT}" =~ ^[0-9]+$ ]] && [ "${RELAY_MIN_PORT}" -ge 1 ] && [ "${RELAY_MIN_PORT}" -le 65535 ] || die "RELAY_MIN_PORT 无效。"
  [[ "${RELAY_MAX_PORT}" =~ ^[0-9]+$ ]] && [ "${RELAY_MAX_PORT}" -ge 1 ] && [ "${RELAY_MAX_PORT}" -le 65535 ] || die "RELAY_MAX_PORT 无效。"
  [ "${RELAY_MIN_PORT}" -le "${RELAY_MAX_PORT}" ] || die "RELAY_MIN_PORT 不能大于 RELAY_MAX_PORT。"
  [[ "${TURN_TTL}" =~ ^[0-9]+$ ]] && [ "${TURN_TTL}" -ge 300 ] && [ "${TURN_TTL}" -le 3600 ] || die "TURN_CREDENTIAL_TTL must be between 300 and 3600 seconds."
}

validate_api_url() {
  [[ "${API_BASE_URL}" =~ ^https:// ]] || die "自建中继 API 必须使用 HTTPS。"
}

prompt_credentials() {
  if [ -z "${ACCOUNT}" ]; then
    read -r -p "locRDP 账号或手机号: " ACCOUNT
  fi
  if [ -z "${PASSWORD}" ]; then
    read -r -s -p "locRDP 密码: " PASSWORD
    echo
  fi
  [ -n "${ACCOUNT}" ] && [ -n "${PASSWORD}" ] || die "账号和密码不能为空。"
}

authorize_account() {
  local payload response
  payload="$(printf '%s\0%s' "${ACCOUNT}" "${PASSWORD}" | python3 -c '
import json
import sys
account, password = sys.stdin.buffer.read().split(b"\0", 1)
print(json.dumps({"account": account.decode(), "password": password.decode()}, ensure_ascii=False))
')"
  response="$(printf '%s' "${payload}" | curl -fsS --connect-timeout 10 --max-time 30 \
    -H 'Content-Type: application/json' \
    --data-binary @- "${AUTHORIZE_URL}")" || die "账号验证请求失败。"
  unset PASSWORD

  read -r SERVER_KEY AUTH_SECRET ENROLLMENT_TOKEN <<EOF
$(printf '%s' "${response}" | python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
except Exception:
    raise SystemExit("API 返回不是有效 JSON")
if data.get("status") != "success":
    raise SystemExit(data.get("message") or "账号验证失败")
for key in ("server_key", "auth_secret", "enrollment_token"):
    if not data.get(key):
        raise SystemExit("API 返回缺少 " + key)
print(data["server_key"], data["auth_secret"], data["enrollment_token"])
')
EOF
  [[ "${SERVER_KEY}" =~ ^self-[a-f0-9]{16}$ ]] || die "API 返回的自建中继编号无效。"
  [[ "${AUTH_SECRET}" =~ ^[a-f0-9]{64}$ ]] || die "API 返回的中继密钥无效。"
  [[ "${ENROLLMENT_TOKEN}" =~ ^[a-f0-9]{64}$ ]] || die "API 返回的绑定令牌无效。"
  echo "账号验证通过。自建中继安装开始。"
}

install_packages() {
  export DEBIAN_FRONTEND=noninteractive
  env -u http_proxy -u https_proxy -u HTTP_PROXY -u HTTPS_PROXY -u ALL_PROXY -u all_proxy apt-get update
  env -u http_proxy -u https_proxy -u HTTP_PROXY -u HTTPS_PROXY -u ALL_PROXY -u all_proxy apt-get install -y ca-certificates curl git iproute2 openssl python3 fail2ban python3-systemd nftables
}

is_valid_ipv4() {
  local ip="${1:-}" a b c d extra octet
  [[ "${ip}" =~ ^[0-9]+(\.[0-9]+){3}$ ]] || return 1
  IFS=. read -r a b c d extra <<< "${ip}"
  [ -z "${extra:-}" ] || return 1
  for octet in "${a}" "${b}" "${c}" "${d}"; do
    [ "${octet}" -ge 0 ] 2>/dev/null && [ "${octet}" -le 255 ] 2>/dev/null || return 1
  done
}

detect_public_ip() {
  if [ -n "${PUBLIC_IP}" ]; then
    is_valid_ipv4 "${PUBLIC_IP}" || die "PUBLIC_IP 无效。"
    return
  fi
  local endpoint response ip=""
  for endpoint in https://4.ipw.cn https://ip.3322.net https://myip.ipip.net; do
    response="$( curl -4 -fsS --noproxy '*' --connect-timeout 5 --max-time 10 "${endpoint}" 2>/dev/null || true)"
    ip="$(printf '%s\n' "${response}" | grep -Eo '([0-9]{1,3}\.){3}[0-9]{1,3}' | head -n 1 || true)"
    if is_valid_ipv4 "${ip}"; then
      PUBLIC_IP="${ip}"
      break
    fi
  done
  is_valid_ipv4 "${PUBLIC_IP}" || die "无法检测公网 IPv4，请设置 PUBLIC_IP 后重试。"
}

prepare_values() {
  if [ -z "${TURN_NAME}" ]; then
    TURN_NAME="$( hostname -s 2>/dev/null || true)"
  fi
  TURN_NAME="$(printf '%s' "${TURN_NAME}" | python3 -c 'import sys; print(sys.stdin.read().strip())')"
  TURN_NAME="${TURN_NAME:-locrdp 自建中继}"
  [ "${#TURN_NAME}" -le 128 ] || die "SELFHOST_TURN_NAME 不能超过 128 个字符。"
  [[ "${TURN_AREA}" =~ ^[a-z]{2,16}$ ]] || die "SELFHOST_TURN_AREA 必须是 2-16 位小写字母。"
}

install_eturnal() {
  echo "正在安装 eturnal..."
  (
    unset http_proxy https_proxy ftp_proxy all_proxy HTTP_PROXY HTTPS_PROXY FTP_PROXY ALL_PROXY
    export no_proxy='*' NO_PROXY='*'
    curl -q -fsS --noproxy '*' --connect-timeout 10 --max-time 300 https://eturnal.net/install | sh
  )
  if [ -x /opt/eturnal/bin/eturnalctl ] && ! command -v eturnalctl >/dev/null 2>&1; then
    ln -sf /opt/eturnal/bin/eturnalctl /usr/local/bin/eturnalctl
  fi
  command -v eturnalctl >/dev/null 2>&1 || [ -x /opt/eturnal/bin/eturnalctl ] || die "eturnal 安装失败。"
}

tune_system() {
  modprobe tcp_bbr 2>/dev/null || true
  if sysctl -n net.ipv4.tcp_available_congestion_control 2>/dev/null | grep -qw bbr; then
    cat >"${SYSCTL_FILE}" <<'EOF'
net.core.default_qdisc = fq
net.core.rmem_max = 67108864
net.core.wmem_max = 67108864
net.core.somaxconn = 4096
net.core.netdev_max_backlog = 10000
net.ipv4.ip_local_port_range = 10240 65535
net.ipv4.tcp_congestion_control = bbr
EOF
    sysctl -p "${SYSCTL_FILE}" >/dev/null || true
  fi
}

write_config() {
  [ ! -f "${CONFIG_FILE}" ] || cp -a "${CONFIG_FILE}" "${CONFIG_FILE}.bak.$(date +%Y%m%d%H%M%S)"
  cat >"${CONFIG_FILE}" <<EOF
eturnal:
  listen:
    -
      ip: "0.0.0.0"
      port: ${TURN_PORT}
      transport: udp
    -
      ip: "0.0.0.0"
      port: ${TURN_PORT}
      transport: tcp
  realm: "${REALM}"
  secret: "${AUTH_SECRET}"
  relay_ipv4_addr: "${PUBLIC_IP}"
  relay_min_port: ${RELAY_MIN_PORT}
  relay_max_port: ${RELAY_MAX_PORT}
  strict_expiry: true
  log_level: warning
  log_dir: stdout
EOF
  chmod 0644 "${CONFIG_FILE}"
}

open_firewall() {
  if command -v ufw >/dev/null 2>&1; then
    ufw allow "${TURN_PORT}/udp" >/dev/null || true
    ufw allow "${TURN_PORT}/tcp" >/dev/null || true
    ufw allow "${RELAY_MIN_PORT}:${RELAY_MAX_PORT}/udp" >/dev/null || true
  fi
  if command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active --quiet firewalld; then
    firewall-cmd --permanent --add-port="${TURN_PORT}/udp" >/dev/null || true
    firewall-cmd --permanent --add-port="${TURN_PORT}/tcp" >/dev/null || true
    firewall-cmd --permanent --add-port="${RELAY_MIN_PORT}-${RELAY_MAX_PORT}/udp" >/dev/null || true
    firewall-cmd --reload >/dev/null || true
  fi
}

configure_fail2ban() {
  command -v fail2ban-client >/dev/null 2>&1 || die "未安装 fail2ban-client。"
  install -d -m 0755 "$FAIL2BAN_CONFIG_DIR" "$FAIL2BAN_JAIL_DIR"
  cat >"$FAIL2BAN_CONFIG_FILE" <<'EOF'
[Definition]
allowipv6 = auto
EOF
  cat >"$FAIL2BAN_JAIL_FILE" <<'EOF'
[sshd]
enabled = true
backend = systemd
port = ssh
banaction = nftables-multiport
maxretry = 5
findtime = 10m
bantime = 1h
EOF
  fail2ban-client -t || die "fail2ban 配置检查失败。"
  systemctl enable fail2ban
  if ! systemctl restart fail2ban; then
    journalctl -u fail2ban --no-pager -n 80 || true
    die "fail2ban 启动失败。"
  fi

  # The systemd unit can become active before the fail2ban socket is ready.
  local attempt
  for attempt in {1..10}; do
    if fail2ban-client ping >/dev/null 2>&1; then
      fail2ban-client status sshd || die "fail2ban 的 sshd 防护未运行。"
      echo "fail2ban SSH 防护已启用（10 分钟内失败 5 次，封禁 1 小时）。"
      return 0
    fi
    sleep 1
  done
  journalctl -u fail2ban --no-pager -n 80 || true
  die "等待 fail2ban 就绪超时。"
}

restart_service() {
  install -d -m 0755 "${SYSTEMD_DROPIN_DIR}"
  cat >"${SYSTEMD_DROPIN_FILE}" <<'EOF'
[Service]
LimitNOFILE=1048576
TasksMax=infinity
EOF
  systemctl daemon-reload
  systemctl enable eturnal
  systemctl restart eturnal
  systemctl is-active --quiet eturnal || {
    journalctl -u eturnal --no-pager -n 80 || true
    die "eturnal 启动失败。"
  }
}

register_server() {
  local timestamp urls canonical signature payload response
  timestamp="$(date +%s)"
  urls="$(printf '["turn:%s:%s?transport=udp","turn:%s:%s?transport=tcp"]' "${PUBLIC_IP}" "${TURN_PORT}" "${PUBLIC_IP}" "${TURN_PORT}")"
  canonical="$(printf '%s\n%s\n%s\n%s\n%s\n%s\n%s' "${timestamp}" "${SERVER_KEY}" "${TURN_NAME}" "${TURN_AREA}" "${urls}" "${AUTH_SECRET}" "${TURN_TTL}")"
  signature="$(printf '%s' "${canonical}" | openssl dgst -sha256 -hmac "${ENROLLMENT_TOKEN}" | awk '{print $NF}')"
  payload="$( python3 - "${SERVER_KEY}" "${TURN_NAME}" "${TURN_AREA}" "${urls}" "${AUTH_SECRET}" "${TURN_TTL}" "${timestamp}" "${ENROLLMENT_TOKEN}" <<'PY'
import json
import sys
key, name, area, urls, secret, ttl, timestamp, token = sys.argv[1:]
print(json.dumps({
    "server_key": key, "server_name": name, "area": area,
    "urls": json.loads(urls), "auth_secret": secret,
    "credential_ttl": ttl, "timestamp": timestamp,
    "enrollment_token": token,
}, ensure_ascii=False))
PY
)"
  response="$(printf '%s' "${payload}" | curl -fsS --connect-timeout 10 --max-time 30 \
    -H 'Content-Type: application/json' \
    -H "X-Locrdp-Selfhost-Signature: ${signature}" \
    --data-binary @- "${REGISTER_URL}")" || die "自建中继绑定请求失败。"
  printf '%s' "${response}" | python3 -c '
import json, sys
data = json.load(sys.stdin)
if data.get("status") != "success":
    raise SystemExit(data.get("message") or "自建中继绑定失败")
' || die "自建中继绑定失败。"
}

save_install_state() {
  cat >"${STATE_FILE}" <<EOF
SERVER_KEY=${SERVER_KEY}
EOF
  chmod 0600 "${STATE_FILE}"
}

load_install_state() {
  local saved_server_key=""
  if [ -r "${STATE_FILE}" ]; then
    saved_server_key="$(sed -n 's/^SERVER_KEY=//p' "${STATE_FILE}" | head -n 1)"
  fi
  if [[ "${saved_server_key}" =~ ^self-[a-f0-9]{16}$ ]]; then
    SERVER_KEY="${saved_server_key}"
  fi
}

login_account() {
  local payload response
  payload="$(printf '%s\0%s' "${ACCOUNT}" "${PASSWORD}" | python3 -c '
import json
import sys
account, password = sys.stdin.buffer.read().split(b"\0", 1)
print(json.dumps({"account": account.decode(), "password": password.decode()}, ensure_ascii=False))
')"
  response="$(printf '%s' "${payload}" | curl -fsS --connect-timeout 10 --max-time 30 \
    -H 'Content-Type: application/json' \
    --data-binary @- "${LOGIN_URL}")" || die "账号登录请求失败。"
  AUTH_TOKEN="$(printf '%s' "${response}" | python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
except Exception:
    raise SystemExit("API 返回不是有效 JSON")
if data.get("status") != "success" or not data.get("token"):
    raise SystemExit(data.get("message") or "账号登录失败")
print(data["token"])
')" || die "账号登录失败。"
  unset PASSWORD
}

select_relay_for_uninstall() {
  local response relay_options key name choice index expected_key
  local -a relay_keys=()
  expected_key="${SERVER_KEY}"
  SERVER_KEY=""

  response="$(curl -fsS --connect-timeout 10 --max-time 30 \
    -H "Authorization: Bearer ${AUTH_TOKEN}" "${PROFILE_URL}")" || die "获取会员中心自建节点失败。"
  relay_options="$(printf '%s' "${response}" | python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
except Exception:
    raise SystemExit("API 返回不是有效 JSON")
if data.get("status") != "success":
    raise SystemExit(data.get("message") or "获取自建节点失败")
profile = data.get("profile") or {}
for relay in profile.get("self_hosted_turns") or []:
    key = str(relay.get("server_key") or "").strip().lower()
    name = str(relay.get("name") or key).replace("\t", " ").replace("\n", " ")
    if key:
        print(key + "\t" + name)
')" || die "获取会员中心自建节点失败。"

  [ -n "${relay_options}" ] || {
    echo "会员中心没有可删除的自建节点。"
    SERVER_KEY=""
    return 0
  }

  while IFS=$'\t' read -r key name; do
    [[ "${key}" =~ ^self-[a-f0-9]{16}$ ]] || continue
    relay_keys+=("${key}")
    echo "${#relay_keys[@]}) ${name} (${key})"
  done <<<"${relay_options}"

  [ "${#relay_keys[@]}" -gt 0 ] || die "会员中心返回的自建节点编号无效。"
  if [ -n "${expected_key}" ]; then
    for key in "${relay_keys[@]}"; do
      if [ "${key}" = "${expected_key}" ]; then
        SERVER_KEY="${key}"
        return 0
      fi
    done
    die "保存的自建节点编号不属于当前账号，未执行卸载。"
  fi
  if [ "${#relay_keys[@]}" -eq 1 ]; then
    SERVER_KEY="${relay_keys[0]}"
    return 0
  fi

  read -r -p "请输入要删除的节点编号: " choice || choice=""
  if [[ "${choice}" =~ ^[0-9]+$ ]] && [ "${choice}" -ge 1 ] && [ "${choice}" -le "${#relay_keys[@]}" ]; then
    index=$((choice - 1))
    SERVER_KEY="${relay_keys[${index}]}"
  elif [[ "${choice}" =~ ^self-[a-f0-9]{16}$ ]]; then
    SERVER_KEY="${choice}"
  else
    die "节点编号无效，已取消卸载。"
  fi
}

delete_member_node() {
  local payload response result_status result_message
  validate_api_url
  require_api_tools
  prompt_credentials
  login_account
  load_install_state
  select_relay_for_uninstall
  if [ -z "${SERVER_KEY}" ]; then
    unset AUTH_TOKEN
    return 0
  fi

  payload="$(python3 - "${SERVER_KEY}" <<'PY'
import json
import sys
print(json.dumps({"action": "delete", "server_key": sys.argv[1]}, ensure_ascii=False))
PY
)"
  response="$(printf '%s' "${payload}" | curl -fsS --connect-timeout 10 --max-time 30 \
    -H 'Content-Type: application/json' \
    -H "Authorization: Bearer ${AUTH_TOKEN}" \
    --data-binary @- "${DELETE_RELAY_URL}")" || die "会员中心删除自建节点请求失败。"
  result_status="$(printf '%s' "${response}" | python3 -c '
import json, sys
try:
    data = json.load(sys.stdin)
except Exception:
    raise SystemExit("API 返回不是有效 JSON")
print(str(data.get("status") or "error") + "\t" + str(data.get("message") or ""))
')" || die "会员中心删除自建节点返回无效。"
  result_message="${result_status#*$'\t'}"
  result_status="${result_status%%$'\t'*}"
  unset AUTH_TOKEN

  if [ "${result_status}" = "success" ]; then
    echo "会员中心自建节点 ${SERVER_KEY} 已删除。"
    return 0
  fi
  die "会员中心删除自建节点失败：${result_message}"
}

print_result() {
  echo
  echo "自建中继已安装并绑定到 locRDP 账号。"
  echo "TURN URL:"
  echo "turn:${PUBLIC_IP}:${TURN_PORT}?transport=udp"
  echo "turn:${PUBLIC_IP}:${TURN_PORT}?transport=tcp"
  echo "TURN server key: ${SERVER_KEY}"
  echo "本脚本不安装官方配额模块、流量上报模块或会话限速补丁。"
  echo "Config: ${CONFIG_FILE}"
  echo "fail2ban 状态：systemctl status fail2ban --no-pager"
  echo "SSH 防护状态：fail2ban-client status sshd"
  echo "封禁 IP 列表：fail2ban-client get sshd banip"
  echo "请在云安全组放行 UDP/TCP ${TURN_PORT} 和 UDP ${RELAY_MIN_PORT}-${RELAY_MAX_PORT}。"
}

install_flow() {
  need_root
  require_debian
  install_packages
  require_tools
  validate_ports
  configure_fail2ban
  prompt_credentials
  prepare_values
  detect_public_ip
  tune_system
  install_eturnal
  # Enrollment expires quickly; request it only once package installation has finished.
  authorize_account
  write_config
  open_firewall
  restart_service
  register_server
  save_install_state
  print_result
}

uninstall_flow() {
  need_root

  if [ "${SELFHOST_UNINSTALL_FORCE:-0}" != "1" ]; then
    echo "此操作会停止并删除本机的 eturnal 服务、配置和安装文件。"
    echo "它会先删除 locRDP 会员中心中的对应自建中继记录。"
    echo "本机防火墙规则不会自动删除。"
    local answer
    read -r -p "确认卸载本机 eturnal？输入 yes 继续: " answer || answer=""
    case "${answer}" in
      y|Y|yes|YES|Yes) ;;
      *)
        echo "已取消卸载。"
        return 0
        ;;
    esac
  fi

  delete_member_node
  echo "正在卸载 eturnal..."
  if command -v systemctl >/dev/null 2>&1; then
    systemctl disable --now eturnal >/dev/null 2>&1 || true
  fi

  rm -f -- "${SYSTEMD_DROPIN_FILE}" "${CONFIG_FILE}" "${SYSCTL_FILE}" "${STATE_FILE}"
  rmdir --ignore-fail-on-non-empty "${SYSTEMD_DROPIN_DIR}" 2>/dev/null || true
  rm -f -- /etc/systemd/system/eturnal.service

  if [ -L /usr/local/bin/eturnalctl ] &&
    [ "$(readlink -f /usr/local/bin/eturnalctl 2>/dev/null || true)" = "${ETURNAL_INSTALL_DIR}/bin/eturnalctl" ]; then
    rm -f -- /usr/local/bin/eturnalctl
  fi
  rm -rf -- "${ETURNAL_INSTALL_DIR}"

  if command -v systemctl >/dev/null 2>&1; then
    systemctl daemon-reload
  fi
  echo "本机 eturnal 已卸载。"
  echo "如不再需要，请手动检查并删除此前放行的 TURN 防火墙规则。"
}

usage() {
  cat <<'EOF'
用法：
  sudo bash locrdp-selfhost-eturnal-setup-NOsshProxy.sh              进入菜单
  sudo bash locrdp-selfhost-eturnal-setup-NOsshProxy.sh install     安装或重新绑定
  sudo bash locrdp-selfhost-eturnal-setup-NOsshProxy.sh update      仅更新 eturnal，保留配置和绑定
  sudo bash locrdp-selfhost-eturnal-setup-NOsshProxy.sh uninstall   卸载本机 eturnal

安装时从 eturnal 官方上游直接下载安装。
卸载时可设置 SELFHOST_UNINSTALL_FORCE=1 跳过确认提示，但仍需登录账号删除会员中心节点。
EOF
}

menu() {
  local choice
  while :; do
    echo
    echo "=== locRDP 自建中继管理 ==="
    echo "1) 安装或重新绑定 eturnal"
    echo "2) 卸载 eturnal"
    echo "3) 仅更新 eturnal（保留配置和绑定）"
    echo "0) 退出"
    read -r -p "请选择 [0-3]: " choice || choice="0"
    case "${choice}" in
      1) install_flow; return ;;
      2) uninstall_flow; return ;;
      3) update_eturnal; return ;;
      0|"") echo "已退出。"; return 0 ;;
      *) echo "无效选择，请输入 0、1、2 或 3。" ;;
    esac
  done
}

# Keep this update path standalone for single-file downloads.
UPDATE_DIR=""
UPDATE_COMMITTED=0
UPDATE_OLD=""
UPDATE_PORT=""
UPDATE_LISTENERS=""
UPDATE_UNIT="/etc/systemd/system/eturnal.service"

relay_listeners() {
  local pid
  pid="$(systemctl show eturnal -p MainPID --value)" || return 1
  [[ "$pid" =~ ^[1-9][0-9]*$ ]] || return 1
  ss -H -lntup "sport = :$UPDATE_PORT" |
    awk -v owner="pid=$pid," 'index($0,owner) {print $1, $5}' | LC_ALL=C sort
}

relay_healthy() {
  local version="$1" result listeners
  systemctl is-active --quiet eturnal || return 1
  result="$(timeout 10 /opt/eturnal/bin/eturnalctl eval \
    "{ok,\"$version\"}=application:get_key(eturnal,vsn),{module,turn}=code:ensure_loaded(turn),ok.")" || return 1
  [[ "${result//[[:space:]]/}" == ok ]] || return 1
  listeners="$(relay_listeners)" && [[ "$listeners" == "$UPDATE_LISTENERS" ]]
}

restore_eturnal() {
  systemctl stop eturnal || return 1
  if [[ -d "$UPDATE_DIR/previous" ]]; then
    if [[ -e /opt/eturnal ]]; then
      mv -T /opt/eturnal "$UPDATE_DIR/rejected" || return 1
    fi
    mv -T "$UPDATE_DIR/previous" /opt/eturnal || return 1
    cp -a "$UPDATE_DIR/eturnal.service" "$UPDATE_UNIT" || return 1
    systemctl daemon-reload || return 1
  fi
  systemctl reset-failed eturnal || true
  systemctl start eturnal && relay_healthy "$UPDATE_OLD"
}

finish_update() {
  local status=$?
  trap - EXIT
  trap '' HUP INT TERM
  if [[ "$UPDATE_COMMITTED" == 0 && -f "$UPDATE_DIR/switching" ]]; then
    status=1
    echo "更新未完成，正在恢复旧版 eturnal..." >&2
    if restore_eturnal; then
      echo "旧版 $UPDATE_OLD 已恢复，控制接口和监听检查通过。" >&2
    else
      echo "自动恢复未通过检查，请立即检查 eturnal。保留现场目录 $UPDATE_DIR" >&2
      exit 1
    fi
  fi
  rm -rf -- "$UPDATE_DIR"
  exit "$status"
}

update_eturnal() {
  local arch version staged
  need_root
  require_debian
  exec 9>/run/locrdp-eturnal-update.lock
  flock -n 9 || die "已有 eturnal 更新正在进行。"
  [[ -x /opt/eturnal/bin/eturnalctl && ! -L /opt/eturnal &&
     -f "$UPDATE_UNIT" && ! -L "$UPDATE_UNIT" && -s "$CONFIG_FILE" &&
     -s "$SYSTEMD_DROPIN_FILE" && ! -e "$SYSTEMD_DROPIN_DIR/99-locrdp-throughput.conf" ]] ||
    die "未找到匹配的中继安装，已取消更新。"
  if grep -Eq '^[[:space:]]+mod_locrdp_quota:' "$CONFIG_FILE"; then die "不能用自建脚本更新官方中继。"; fi
  UPDATE_OLD="$(awk 'NR==1 {print $2}' /opt/eturnal/releases/start_erl.data)"
  [[ "$UPDATE_OLD" =~ ^[0-9]+(\.[0-9]+)+$ ]] || die "无法识别当前版本。"
  UPDATE_PORT="$(awk '$1=="port:" {print $2}' "$CONFIG_FILE" | sort -u)"
  [[ "$UPDATE_PORT" =~ ^[0-9]{1,5}$ ]] || die "无法确定原中继监听端口。"
  UPDATE_LISTENERS="$(relay_listeners)"
  grep -q '^tcp ' <<< "$UPDATE_LISTENERS" && grep -q '^udp ' <<< "$UPDATE_LISTENERS" &&
    relay_healthy "$UPDATE_OLD" || die "原中继未通过健康检查，已取消更新。"
  case "$(uname -m)" in
    x86_64) arch=x64 ;;
    aarch64) arch=arm64 ;;
    *) die "不支持此处理器架构。" ;;
  esac
  UPDATE_DIR="$(mktemp -d /opt/.locrdp-eturnal.XXXXXX)"
  trap finish_update EXIT
  trap 'exit 129' HUP
  trap 'exit 130' INT
  trap 'exit 143' TERM
  # Read only the release number. Never run the upstream installer over the live tree.
  curl -fsS --proto '=https' --connect-timeout 10 --max-time 60 https://eturnal.net/install -o "$UPDATE_DIR/install"
  version="$(sed -nE "s/^rel_vsn='([0-9]+(\\.[0-9]+)+)'$/\\1/p" "$UPDATE_DIR/install")"
  [[ "$version" =~ ^[0-9]+(\.[0-9]+)+$ ]] || die "无法识别上游版本。"
  if [[ "$version" == "$UPDATE_OLD" ]]; then
    echo "eturnal $version 已是最新版本，无需重启。"
    return 0
  fi
  dpkg --compare-versions "$version" gt "$UPDATE_OLD" || die "拒绝降级 eturnal。"
  echo "准备更新 eturnal $UPDATE_OLD → $version，切换时会中断现有会话。"
  curl -fsS --proto '=https' --connect-timeout 10 --max-time 300 \
    "https://eturnal.net/eturnal-$version-linux-glibc-$arch.tar.gz" -o "$UPDATE_DIR/release.tar.gz"
  tar --no-same-owner --same-permissions -xzf "$UPDATE_DIR/release.tar.gz" -C "$UPDATE_DIR"
  staged="$UPDATE_DIR/eturnal"
  [[ -x "$staged/bin/eturnalctl" && -x "$staged/bin/eturnal" && -s "$staged/etc/systemd/system/eturnal.service" &&
     "$(awk 'NR==1 {print $2}' "$staged/releases/start_erl.data")" == "$version" ]] ||
    die "新版安装包结构或版本异常。"
  chgrp eturnal "$staged/etc/eturnal.yml"
  cp -a "$UPDATE_UNIT" "$UPDATE_DIR/eturnal.service"
  relay_healthy "$UPDATE_OLD" || die "原服务状态已变化，取消切换。"
  touch "$UPDATE_DIR/switching"
  systemctl stop eturnal
  mv -T /opt/eturnal "$UPDATE_DIR/previous"
  mv -T "$staged" /opt/eturnal
  install -m 0644 /opt/eturnal/etc/systemd/system/eturnal.service "$UPDATE_UNIT"
  systemctl daemon-reload
  systemctl start eturnal
  relay_healthy "$version" || die "新版控制接口、版本或监听检查失败。"
  UPDATE_COMMITTED=1
  echo "eturnal 已更新到 $version，原配置和节点登记保持不变。"
}

main() {
  case "${1:-}" in
    "") menu ;;
    install|--install|-i|1) install_flow ;;
    uninstall|--uninstall|-u|2) uninstall_flow ;;
    update|upgrade|--update|--upgrade|3) update_eturnal ;;
    help|--help|-h) usage ;;
    *) usage; die "未知操作：${1}" ;;
  esac
}

main "$@"
