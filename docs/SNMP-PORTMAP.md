# MikroTik: карта портов для панели трафика (v4.4.2)

## Зачем
SNMP отдаёт трафик с меткой `ifIndex` (номер интерфейса роутера). Номер ≠ номеру
порта: ether1 не обязан быть if1 (все интерфейсы — физические, bridge, vlan, VPN —
нумеруются сквозной нумерацией RouterOS). Имена вида `ether5_kaliningrad` тоже
не говорят, какое устройство за портом. Решение — **карта портов как метрика**.

## Раскладка портов MK1 (192.168.88.1), проверена snmpwalk 06.12.2026
| ifIndex | ifName (RouterOS) | Устройство |
|---|---|---|
| 1 | sfp1 | — |
| 2 | ether1 | WAN МТС |
| 3 | ether2 | MK2 ROUTER2 |
| 4 | ether3 | Свитч HP .14 |
| 5 | ether4 | QNAP NAS .54 |
| 6 | ether5_kaliningrad | ПК .35 |
| 7 | ether6_novgorod | monitor .36 |
| 8 | ether7_HP | ZYXEL (.27/.37/.20) |
| 9 | ether8_ilo_hp | HP iLO .69 |
| 10 | ether9 | license .70 |
| 11 | ether10 | GitLab .150 |
| 12 | bridge1 | bridge1 |
| 25 | l2tp-in-miniMikrot | l2tp miniMikrot .73 |
| 30 | wireguard-yura-office | WG yura-office |

## Установка (monitor)
```bash
sudo cp configs/grafana/textfile/mikrotik_ports.prom /var/lib/prometheus/node-exporter/
curl -s localhost:9100/metrics | grep -c mikrotik_port_device   # маркер: 13+
```

## Запрос панели «MikroTik: трафик интерфейсов»
```promql
sum by (device) (rate(ifHCInOctets{instance="192.168.88.1"}[5m])
  * on(ifIndex) group_left(device) mikrotik_port_device)
```

## ⚠ Грабли (стоили нам одной итерации)
1. **Label `instance` в .prom-файле перезаписывается Prometheus при скрейпе** —
   в Prometheus метрика получает `instance="192.168.88.36"` (адрес node-exporter),
   а наш адрес уходит в `exported_instance`. Join `on(instance, ifIndex)` даёт
   «No data». Склейка — строго `on(ifIndex)`.
2. При смене подключений правится одна строка в .prom (имя портов на самом
   MikroTik переименовывать не нужно).
