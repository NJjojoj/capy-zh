# Capy 中文界面补丁：还原为英文原版
# 用法：powershell -ExecutionPolicy Bypass -File .\uninstall.ps1
$ErrorActionPreference = 'Stop'

function Find-CapyRenderer {
  $candidates = @()
  $candidates += (Join-Path $env:LOCALAPPDATA 'Programs\Capy')
  $candidates += 'D:\Apps\Capy'
  $candidates += 'C:\Program Files\Capy'
  $candidates += 'C:\Program Files (x86)\Capy'
  try {
    Get-ChildItem 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue | ForEach-Object {
      $p = Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue
      if ($p.DisplayName -like 'Capy*' -and $p.InstallLocation) { $candidates += $p.InstallLocation }
    }
  } catch {}
  try {
    $proc = Get-Process -Name 'Capy' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($proc -and $proc.Path) { $candidates += (Split-Path $proc.Path -Parent) }
  } catch {}
  foreach ($c in ($candidates | Where-Object { $_ } | Select-Object -Unique)) {
    $r = Join-Path $c 'resources\renderer'
    if (Test-Path (Join-Path $r '_shell.html')) { return $r }
  }
  return $null
}

$renderer = Find-CapyRenderer
if (-not $renderer) {
  Write-Host '找不到 Capy 客户端目录。' -ForegroundColor Red
  exit 1
}

$shell = Join-Path $renderer '_shell.html'
$bak = Join-Path $renderer '_shell.html.bak'
$zhDir = Join-Path $renderer 'capy-zh'

if (Test-Path $bak) {
  Copy-Item -Force $bak $shell
  Remove-Item -Force $bak
  Write-Host '已还原 _shell.html。'
} else {
  Write-Host '没有找到备份 _shell.html.bak，跳过还原。'
}
if (Test-Path $zhDir) {
  Remove-Item -Recurse -Force $zhDir
  Write-Host '已删除 capy-zh 目录。'
}

Get-ChildItem -Path (Join-Path $renderer 'assets') -Filter 'index-*.js.bak' -File -ErrorAction SilentlyContinue | ForEach-Object {
  $orig = $_.FullName.Substring(0, $_.FullName.Length - 4)
  Copy-Item -Force $_.FullName $orig
  Remove-Item -Force $_.FullName
  Write-Host '已还原设置搜索补丁。'
}

$asarBak = Join-Path (Split-Path (Split-Path $renderer -Parent) -Parent) 'resources\app.asar.bak'
$asar = Join-Path (Split-Path (Split-Path $renderer -Parent) -Parent) 'resources\app.asar'
if (Test-Path $asarBak) {
  Copy-Item -Force $asarBak $asar
  Remove-Item -Force $asarBak
  Write-Host '已还原 app.asar（原生菜单）。'
}

Write-Host '完成。请重启 Capy 客户端生效。' -ForegroundColor Green
