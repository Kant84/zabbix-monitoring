# fix-dashboard-traffic.ps1 — v4.4.2: join трафика по ifIndex (без instance)
$ErrorActionPreference = 'Stop'
$p = 'configs/grafana/dashboards/all-servers.json'
$d = Get-Content $p -Raw -Encoding utf8 | ConvertFrom-Json
$fixed = 0
foreach ($pt in $d.panels) {
  if ($pt.title -like 'MikroTik: трафик*') {
    if ($pt.targets[0].expr -match 'on\(instance, ifIndex\)') {
      $pt.targets[0].expr = 'sum by (device) (rate(ifHCInOctets{instance="192.168.88.1"}[5m]) * on(ifIndex) group_left(device) mikrotik_port_device)'
      $pt.targets[1].expr = 'sum by (device) (rate(ifHCOutOctets{instance="192.168.88.1"}[5m]) * on(ifIndex) group_left(device) mikrotik_port_device)'
      $fixed++
    }
  }
}
if ($fixed -eq 0) { Write-Host 'ALREADY OK (или панель не найдена — проверь вручную)'; exit 0 }
$d.version = $d.version + 1
$d | ConvertTo-Json -Depth 100 | Set-Content $p -Encoding utf8
Write-Host "TRAFFIC JOIN FIXED: $fixed"
