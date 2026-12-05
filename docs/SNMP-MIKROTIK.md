# Мониторинг MikroTik по SNMP (настройка с нуля)

Офисные роутеры MK1 (192.168.88.1) и MK2 (192.168.88.10) под наблюдением через
snmp_exporter: трафик интерфейсов, CPU, состояние линков, алерт при недоступности.
Скриншоты настроек Winbox: `docs/images/snmp-*.png`.

## Часть 1. Настройка MikroTik (Winbox, ~2 минуты на роутер)

**1. Включить SNMP:** `IP → SNMP` → вкладка Configuration → галочка **Enabled** →
**Apply/OK**. (Trap-настройки не нужны — мы опрашиваем, а не принимаем ловушки.)

![SNMP Enabled](images/snmp-enabled.png)

**2. Community (доступ ТОЛЬКО для сервера мониторинга):** вкладка **Communities** → **+**:
- Name: `monro`
- Addresses: `192.168.88.36` (сервер monitor; без маски = /32 — норма)
- Security: none, **Read Access** ✓, Write Access — пусто
- Comment: `Мониторинг (сервер 192.168.88.36)`
- Запись **Enabled** ✓ → OK

![SNMP Community monro](images/snmp-community.png)

Снаружи сеть SNMP не видит: роутер отвечает только на `192.168.88.36`.

**3. Firewall:** `IP → Firewall → Filter Rules` → **+**:
- Chain: `input`, Protocol: `udp` (17), Dst.Port: `161`, Src.Address: `192.168.88.36`
- Action: `accept`, Comment: `SNMP monitoring server` → OK
- **Перетащить правило вверх списка** — выше `drop all not coming from LAN`
  (иначе пакеты умрут раньше разрешения). Проверка: Statistics правила — счётчик
  растёт при опросе.

![Firewall rule](images/snmp-firewall-rule.png)
![Rule statistics — пакеты от мониторинга доходят](images/snmp-firewall-stats.png)

**4. Проверка с сервера мониторинга:**
```bash
snmpget -v2c -c monro 192.168.88.1 1.3.6.1.2.1.1.3.0   # ответ = uptime (например Timeticks)
```

## Часть 2. Серверная часть (monitor)

### 2.1. snmp_exporter — ТОЛЬКО современная версия

Debian-пакет `prometheus-snmp-exporter` (0.20.0, 2018 г.) — несовместим по формату
конфига и глючит с RB2011. Ставим свежий релиз с GitHub:
```bash
TAG=$(curl -s https://api.github.com/repos/prometheus/snmp_exporter/releases/latest | grep '"tag_name"' | cut -d'"' -f4)
wget -q "https://github.com/prometheus/snmp_exporter/releases/download/${TAG}/snmp_exporter-${TAG#v}.linux-amd64.tar.gz"
tar xzf "snmp_exporter-${TAG#v}.linux-amd64.tar.gz"
sudo cp "snmp_exporter-${TAG#v}.linux-amd64/snmp_exporter" /usr/local/bin/snmp_exporter
```
Переопределение systemd-юнита на новый бинарник (`/etc/systemd/system/prometheus-snmp-exporter.service.d/override.conf`):
```ini
[Service]
ExecStart=
ExecStart=/usr/local/bin/snmp_exporter --config.file=/etc/prometheus/snmp.yml --web.listen-address=:9116
```
`sudo systemctl daemon-reload && sudo systemctl restart prometheus-snmp-exporter`

### 2.2. Конфиг /etc/prometheus/snmp.yml (формат v0.23+: auths + modules)

⚠ Формат файла ЖЁСТКО привязан к версии бинарника. В новых версиях: community живёт
в секции `auths`, модули — без community; метрики без явных `metrics:`-описаний НЕ
появляются; модуль-level `lookups` не существует (lookups — только внутри метрик).

```yaml
auths:
  monro_v2:
    community: monro
    version: 2
modules:
  mikrotik:
    walk:
    - 1.3.6.1.2.1.2.2.1.2    # ifDescr
    - 1.3.6.1.2.1.2.2.1.8    # ifOperStatus
    - 1.3.6.1.2.1.31.1.1.1.6 # ifHCInOctets
    - 1.3.6.1.2.1.31.1.1.1.10# ifHCOutOctets
    - 1.3.6.1.2.1.25.3.3.1.2 # hrProcessorLoad
    get:
    - 1.3.6.1.2.1.1.3.0      # sysUpTime
    metrics:
    - name: sysUpTime
      oid: 1.3.6.1.2.1.1.3
      type: gauge
      help: Uptime
    - name: ifDescr
      oid: 1.3.6.1.2.1.2.2.1.2
      type: DisplayString
      help: Interface description
      indexes:
      - labelname: ifIndex
        type: gauge
    - name: ifOperStatus
      oid: 1.3.6.1.2.1.2.2.1.8
      type: gauge
      help: Interface operational state
      indexes:
      - labelname: ifIndex
        type: gauge
    - name: ifHCInOctets
      oid: 1.3.6.1.2.1.31.1.1.1.6
      type: counter
      help: Incoming traffic
      indexes:
      - labelname: ifIndex
        type: gauge
    - name: ifHCOutOctets
      oid: 1.3.6.1.2.1.31.1.1.1.10
      type: counter
      help: Outgoing traffic
      indexes:
      - labelname: ifIndex
        type: gauge
    - name: hrProcessorLoad
      oid: 1.3.6.1.2.1.25.3.3.1.2
      type: gauge
      help: CPU load
      indexes:
      - labelname: hrDeviceIndex
        type: gauge
```

### 2.3. Job в prometheus.yml — ВАЖНО: endpoint /snmp

⚠ В snmp_exporter v0.23+ SNMP-опрос живёт на endpoint **`/snmp`** (не `/metrics` —
там только собственные метрики экспортёра). Без `metrics_path: /snmp` Prometheus
получает пустоту, при этом `up` будет 1 — ловушка, стоившая нам дня:
```yaml
  - job_name: 'snmp'
    scrape_interval: 60s
    metrics_path: /snmp            # <-- ОБЯЗАТЕЛЬНО в новых версиях
    static_configs:
      - targets: ['192.168.88.1'] # MK1; MK2 — при необходимости
        labels: {device: 'mikrotik'}
    params:
      module: ['mikrotik']
      auth: ['monro_v2']
    relabel_configs:
      - source_labels: [__address__]
        target_label: __param_target
      - source_labels: [__param_target]
        target_label: instance
      - target_label: __address__
        replacement: 127.0.0.1:9116
```

### 2.4. Проверка (по порядку)
```bash
# 1. экспортёр жив и конфиг парсится:
systemctl is-active prometheus-snmp-exporter
# 2. ручной опрос (именно /snmp!):
curl -s 'localhost:9116/snmp?module=mikrotik&auth=monro_v2&target=192.168.88.1' | grep -cE 'ifHCInOctets|hrProcessorLoad'
# 3. в Prometheus (после ≤1 мин):
curl -s 'localhost:9090/api/v1/query?query=hrProcessorLoad'   # -> значение 0..100
```

## Часть 3. Грабли (собрано в бою 05.12.2026)

| Симптом | Причина |
|---|---|
| `curl :9116/metrics?...` = только go_* | Это не тот endpoint: в новых версиях SNMP на `/snmp` |
| `field community/lookups/... not found` | Формат конфига не той версии (0.20 vs 0.23+). Не миксовать |
| `request timeout` от экспортёра | На роутере SNMP выключен, community без адреса сервера или firewall режет udp/161 |
| `No route to host` | RouterOS фильтрует по src: не наш IP в Addresses community / нет firewall-правила |
| В Prometheus пусто, `up=1` | metrics_path не /snmp (см. выше) — самая коварная ловушка |
| Ошибка парсинга на гигантском файле | Не редактировать официальный snmp.yml «внаглую»: правки только своего модуля, dry-run перед рестартом |
