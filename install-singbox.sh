#!/bin/bash
set -e

echo "=== Автоматическая установка и настройка sing-box ==="
echo ""

# Проверка root прав
if [ "$(id -u)" -ne 0 ]; then
    echo "Ошибка: скрипт нужно запускать от root" >&2
    exit 1
fi

# 1. Установка sing-box
echo "[1/5] Установка sing-box..."
bash <(curl -fsSL https://sing-box.app/deb-install.sh)
echo "✓ sing-box установлен"

# 2. Скачивание и обработка списка доменов
echo "[2/5] Скачивание списка доменов..."
URL="https://raw.githubusercontent.com/ImMALWARE/dns.malw.link/refs/heads/master/hosts"
TMP_FILE="$(mktemp)"
OUTPUT_FILE="/etc/sing-box/domains.txt"

if ! wget -q -O "$TMP_FILE" "$URL"; then
    echo "Ошибка: не удалось скачать файл." >&2
    rm -f "$TMP_FILE"
    exit 1
fi

# Обработка:
# - пропускаем пустые строки и комментарии (#)
# - пропускаем строки, начинающиеся с 0.0.0.0
# - из остальных удаляем IP и оставляем только домен
awk '
    NF == 0 { next }
    $1 ~ /^#/ { next }
    $1 == "0.0.0.0" { next }
    /^[[:space:]]*$/ { next }
    { print $2 }
' "$TMP_FILE" > "$OUTPUT_FILE"

rm -f "$TMP_FILE"
DOMAIN_COUNT=$(wc -l < "$OUTPUT_FILE")
echo "✓ Загружено доменов: $DOMAIN_COUNT"

# 3. Создание скрипта генерации конфига
echo "[3/5] Создание скрипта генерации конфига..."
cat > /etc/sing-box/generate.sh << 'EOF'
#!/bin/bash
DOMAINS=$(grep -v '^$' /etc/sing-box/domains.txt | awk '{printf "\"%s\",", $0}' | sed 's/,$//')
cat > /etc/sing-box/config.json << CONF
{
  "dns": {
    "servers": [
      {"tag": "google", "address": "udp://8.8.8.8"}
    ],
    "strategy": "ipv4_only"
  },
  "inbounds": [
    {"type": "direct", "listen": "::", "listen_port": 443, "network": "tcp", "sniff": true, "sniff_override_destination": true},
    {"type": "direct", "listen": "::", "listen_port": 80, "network": "tcp", "sniff": true, "sniff_override_destination": true}
  ],
  "outbounds": [
    {"type": "direct", "tag": "direct"}
  ],
  "route": {
    "rules": [
      {"action": "hijack-dns", "protocol": "dns"},
      {"action": "route", "domain_suffix": [${DOMAINS}], "outbound": "direct"},
      {"action": "reject"}
    ]
  }
}
CONF
EOF
chmod +x /etc/sing-box/generate.sh
echo "✓ Скрипт генерации создан"

# 4. Генерация конфига
echo "[4/5] Генерация конфигурации..."
/etc/sing-box/generate.sh
echo "✓ Конфигурация сгенерирована"

# 5. Запуск сервиса
echo "[5/5] Запуск sing-box..."
systemctl enable sing-box
systemctl start sing-box
echo "✓ sing-box запущен"

echo ""
echo "=== Установка завершена ==="
echo "Статус сервиса:"
systemctl status sing-box --no-pager | head -5
echo ""
echo "Полезные команды:"
echo "  systemctl status sing-box    - статус"
echo "  systemctl restart sing-box   - перезапуск"
echo "  journalctl -u sing-box -f    - логи"
echo "  /etc/sing-box/generate.sh    - перегенерировать конфиг"
