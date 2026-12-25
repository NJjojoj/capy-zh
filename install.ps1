# Capy 中文界面补丁：安装 / 更新后重新注入
# 用法：右键“使用 PowerShell 运行”，或在 PowerShell 中执行：
#   powershell -ExecutionPolicy Bypass -File .\install.ps1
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
      if ($p.DisplayName -like 'Capy*' -and $p.DisplayIcon) { $candidates += (Split-Path ($p.DisplayIcon -replace ',\d+$','') -Parent) }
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
  Write-Host '找不到 Capy 客户端目录，请确认已安装 Capy 桌面版。' -ForegroundColor Red
  exit 1
}
Write-Host "找到客户端目录：$renderer"

$src = Join-Path $PSScriptRoot 'capy-zh\capy-zh.js'
if (-not (Test-Path $src)) {
  Write-Host "找不到 capy-zh.js：$src" -ForegroundColor Red
  exit 1
}

$zhDir = Join-Path $renderer 'capy-zh'
New-Item -ItemType Directory -Force -Path $zhDir | Out-Null
Copy-Item -Force $src (Join-Path $zhDir 'capy-zh.js')

$shell = Join-Path $renderer '_shell.html'
$bak = Join-Path $renderer '_shell.html.bak'
if (-not (Test-Path $bak)) {
  Copy-Item $shell $bak
}

$html = [System.IO.File]::ReadAllText($shell)
$tag = '<script src="/capy-zh/capy-zh.js"></script>'
if ($html.Contains('/capy-zh/capy-zh.js')) {
  Write-Host '补丁已存在，已更新词典文件。'
} else {
  if (-not $html.Contains('</body>')) {
    Write-Host '_shell.html 结构异常，未找到 </body>，已中止。' -ForegroundColor Red
    exit 1
  }
  $html = $html.Replace('</body>', $tag + '</body>')
  [System.IO.File]::WriteAllText($shell, $html, (New-Object System.Text.UTF8Encoding($false)))
  Write-Host '补丁已注入。'
}

# 让设置搜索支持中文：给设置搜索的匹配函数加上中文匹配
$assets = Join-Path $renderer 'assets'
$oldSearch = 'let r=e=>{let t=e.toLowerCase();return n.every(e=>t.includes(e))}'
$newSearch = 'let r=e=>{let t=e.toLowerCase();let z=window.__capyZhHaystack?window.__capyZhHaystack(e):``;return n.every(e=>t.includes(e)||z.includes(e))}'
$patched = $false
Get-ChildItem -Path $assets -Filter 'index-*.js' -File -ErrorAction SilentlyContinue | ForEach-Object {
  $text = [System.IO.File]::ReadAllText($_.FullName)
  if ($text.Contains($newSearch)) {
    $patched = $true
    return
  }
  if ($text.Contains($oldSearch)) {
    $bakFile = $_.FullName + '.bak'
    if (-not (Test-Path $bakFile)) {
      Copy-Item $_.FullName $bakFile
    }
    $text = $text.Replace($oldSearch, $newSearch)
    [System.IO.File]::WriteAllText($_.FullName, $text, (New-Object System.Text.UTF8Encoding($false)))
    $patched = $true
    Write-Host '已启用中文搜索。'
  }
}
if (-not $patched) {
  Write-Host '未找到设置搜索函数，中文搜索未启用（界面翻译不受影响）。' -ForegroundColor Yellow
}

# 可选：汉化主进程原生菜单（右键菜单、托盘、窗口菜单等，需要 Node.js）
$installDir = Split-Path (Split-Path $renderer -Parent) -Parent
$asarScript = Join-Path $PSScriptRoot 'tools\patch-asar.js'
if ((Test-Path $asarScript) -and (Get-Command node -ErrorAction SilentlyContinue)) {
  try {
    & node $asarScript $installDir
  } catch {
    Write-Host '原生菜单汉化失败，已跳过（界面翻译不受影响）。' -ForegroundColor Yellow
  }
} else {
  Write-Host '未检测到 Node.js，跳过原生菜单汉化（界面翻译不受影响）。' -ForegroundColor Yellow
}

Write-Host '完成。请重启 Capy 客户端生效。' -ForegroundColor Green
