#!/bin/sh
set -e

PORT=${PORT:-8080}
UUID=${UUID:-$(xray uuid)}
VLESS_WS_PATH=${vless_ws_path:-/vless_ws}
VMESS_WS_PATH=${vmess_ws_path:-/vmess_ws}
VLESS_XHTTP_PATH=${vless_xhttp_path:-/xhttp}
DOMAIN=${RAILWAY_PUBLIC_DOMAIN:-example.com}

# 1. 生成 Xray 配置
cat <<EOF > /app/config.json
{
  "log": { "loglevel": "warning" },
  "inbounds": [
    {
      "listen": "127.0.0.1",
      "port": 10001,
      "protocol": "vless",
      "settings": { "clients": [{ "id": "${UUID}" }], "decryption": "none" },
      "streamSettings": { "network": "ws", "wsSettings": { "path": "${VLESS_WS_PATH}" } }
    },
    {
      "listen": "127.0.0.1",
      "port": 10002,
      "protocol": "vmess",
      "settings": { "clients": [{ "id": "${UUID}" }] },
      "streamSettings": { "network": "ws", "wsSettings": { "path": "${VMESS_WS_PATH}" } }
    },
    {
      "listen": "127.0.0.1",
      "port": 10003,
      "protocol": "vless",
      "settings": { "clients": [{ "id": "${UUID}" }], "decryption": "none" },
      "streamSettings": { "network": "xhttp", "xhttpSettings": { "path": "${VLESS_XHTTP_PATH}" } }
    }
  ],
  "outbounds": [{ "protocol": "freedom" }]
}
EOF

# 2. 生成 Caddy 配置（处理端口分流与伪装站）
cat <<EOF > /app/Caddyfile
:${PORT} {
    @vless_ws path ${VLESS_WS_PATH}*
    reverse_proxy @vless_ws 127.0.0.1:10001

    @vmess_ws path ${VMESS_WS_PATH}*
    reverse_proxy @vmess_ws 127.0.0.1:10002

    @vless_xhttp path ${VLESS_XHTTP_PATH}*
    reverse_proxy @vless_xhttp h2c://127.0.0.1:10003

    handle /${UUID} {
        rewrite * /nodes.html
        root * /app/web
        file_server
    }

    handle {
        root * /app/web
        file_server
    }
}
EOF
caddy fmt --overwrite /app/Caddyfile

# 3. 注入变量生成节点页面
sed -e "s|{{UUID}}|${UUID}|g" \
    -e "s|{{DOMAIN}}|${DOMAIN}|g" \
    -e "s|{{VLESS_WS_PATH}}|${VLESS_WS_PATH}|g" \
    -e "s|{{VMESS_WS_PATH}}|${VMESS_WS_PATH}|g" \
    -e "s|{{VLESS_XHTTP_PATH}}|${VLESS_XHTTP_PATH}|g" \
    /app/web/nodes.html > /app/web/nodes.tmp && mv /app/web/nodes.tmp /app/web/nodes.html

# 4. 启动服务
xray run -c /app/config.json &
exec caddy run --config /app/Caddyfile --adapter caddyfile
