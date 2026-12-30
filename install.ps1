# Capy 中文界面补丁：安装 / 更新后重新注入
# 用法：右键“使用 PowerShell 运行”，或在 PowerShell 中执行：
#   powershell -ExecutionPolicy Bypass -File .\install.ps1
# 说明：所有改动都登记到 resources\capy-zh\manifest.json（含原件备份与可逆替换串），
#       uninstall.ps1 按清单精确回滚；客户端自更新过的文件不会被旧版覆盖。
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

function Get-Sha256($path) {
  $bytes = [System.IO.File]::ReadAllBytes($path)
  $hash = [System.Security.Cryptography.SHA256]::Create()
  try { return ([System.BitConverter]::ToString($hash.ComputeHash($bytes)) -replace '-','').ToLowerInvariant() }
  finally { $hash.Dispose() }
}

function Get-Signature($path) {
  $st = Get-Item -LiteralPath $path
  $unixMs = [int64][Math]::Round(($st.LastWriteTimeUtc - [datetime]'1970-01-01').TotalMilliseconds)
  return [pscustomobject]@{ size = [int64]$st.Length; mtimeMs = $unixMs; sha256 = (Get-Sha256 $path) }
}

function New-EmptyManifest {
  return [pscustomobject]@{ version = 2; asars = [pscustomobject]@{}; files = [pscustomobject]@{}; added = @() }
}

function Read-Manifest($file) {
  if (Test-Path $file) {
    try {
      $m = Get-Content $file -Raw -Encoding UTF8 | ConvertFrom-Json
      if ($null -eq $m.asars) { $m | Add-Member -NotePropertyName asars -NotePropertyValue ([pscustomobject]@{}) -Force }
      if ($null -eq $m.files) { $m | Add-Member -NotePropertyName files -NotePropertyValue ([pscustomobject]@{}) -Force }
      if ($null -eq $m.added) { $m | Add-Member -NotePropertyName added -NotePropertyValue @() -Force }
      return $m
    } catch { Write-Host '清单无法解析，将重建。' -ForegroundColor Yellow }
  }
  return New-EmptyManifest
}

function Write-Manifest($file, $manifest) {
  $dir = Split-Path $file -Parent
  if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
  $json = $manifest | ConvertTo-Json -Depth 10
  # 原子写：先写同目录临时文件再改名替换，避免写到一半留下半截清单。
  Get-ChildItem -LiteralPath $dir -Filter 'manifest.json.tmp-*' -Force -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
  $tmp = Join-Path $dir ('manifest.json.tmp-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
  [System.IO.File]::WriteAllText($tmp, $json, (New-Object System.Text.UTF8Encoding($false)))
  try {
    Move-Item -LiteralPath $tmp -Destination $file -Force
  } catch {
    if (Test-Path $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    throw
  }
}

function Test-CapyRunning($resourcesDir) {
  # 只认目标安装目录下的 Capy 进程：占用待替换文件的正是它们；其他安装副本不算。
  $dir = Split-Path $resourcesDir -Parent
  $prefix = $dir.TrimEnd('\') + '\'
  foreach ($p in (Get-Process -Name 'Capy' -ErrorAction SilentlyContinue)) {
    try {
      $path = $p.Path
      if ($path -and $path.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
    } catch {}
  }
  return $false
}

function Add-ManifestEntry($manifest, $kind, $rel, $entry) {
  $manifest.$kind | Add-Member -NotePropertyName $rel -NotePropertyValue $entry -Force
}

function Test-KnownSha($manifest, $kind, $rel, $sha, [bool]$afterOnly) {
  if (-not $manifest.$kind) { return $false }
  if ($manifest.$kind.PSObject.Properties[$rel]) {
    $e = $manifest.$kind.$rel
    if ($afterOnly) { return ($e.after -and $e.after.sha256 -eq $sha) }
    return (($e.after -and $e.after.sha256 -eq $sha) -or ($e.before -and $e.before.sha256 -eq $sha))
  }
  return $false
}

function Set-FileAtomically($target, $text) {
  # 先写同目录临时文件再改名替换，避免留下半截文件。
  $dir = Split-Path $target -Parent
  $tmp = Join-Path $dir ('.capy-zh-tmp-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
  [System.IO.File]::WriteAllText($tmp, $text, (New-Object System.Text.UTF8Encoding($false)))
  $quarantine = $target + '.replacing'
  if (Test-Path $target) { Move-Item -LiteralPath $target -Destination $quarantine -Force }
  try {
    Move-Item -LiteralPath $tmp -Destination $target -Force
    if (Test-Path $quarantine) { Remove-Item -LiteralPath $quarantine -Force }
  } catch {
    if (-not (Test-Path $target) -and (Test-Path $quarantine)) { Move-Item -LiteralPath $quarantine -Destination $target -Force }
    if (Test-Path $tmp) { Remove-Item -LiteralPath $tmp -Force }
    throw
  }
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

$installDir = Split-Path (Split-Path $renderer -Parent) -Parent
$res = Split-Path $renderer -Parent
if (Test-CapyRunning $res) {
  Write-Host '检测到 Capy 正在运行：请完全退出 Capy（含托盘图标）后重新运行本脚本，本次未做任何改动。' -ForegroundColor Yellow
  exit 1
}
$stateDir = Join-Path $res 'capy-zh'
if (-not (Test-Path $stateDir)) { New-Item -ItemType Directory -Force -Path $stateDir | Out-Null }
$manifestPath = Join-Path $stateDir 'manifest.json'

# 1) 翻译脚本本体
$zhDir = Join-Path $renderer 'capy-zh'
New-Item -ItemType Directory -Force -Path $zhDir | Out-Null
Copy-Item -Force $src (Join-Path $zhDir 'capy-zh.js')
Write-Host '已更新词典文件。'

# 2) 注入 _shell.html + 3) 中文搜索：先收集条目，最后与 patch-asar 的写入合并
$pending = New-EmptyManifest
$shellTag = '<script src="/capy-zh/capy-zh.js"></script>'
$oldSearch = 'let r=e=>{let t=e.toLowerCase();return n.every(e=>t.includes(e))}'
$newSearch = 'let r=e=>{let t=e.toLowerCase();let z=window.__capyZhHaystack?window.__capyZhHaystack(e):``;return n.every(e=>t.includes(e)||z.includes(e))}'

$manifest = Read-Manifest $manifestPath
$shell = Join-Path $renderer '_shell.html'
$html = [System.IO.File]::ReadAllText($shell)
$shellRel = 'renderer\_shell.html'
$shellSig = Get-Signature $shell
if ($html.Contains($shellTag)) {
  if (Test-KnownSha $manifest 'files' $shellRel $shellSig.sha256 $true) {
    Write-Host '界面注入已存在，跳过。'
  } else {
    Write-Host '界面注入已存在（文件随客户端更新过），按现状登记。'
    Add-ManifestEntry $pending 'files' $shellRel ([pscustomobject]@{
      kind = 'file'; original = $null; inject = $shellTag; revert = $shellTag
      before = $shellSig; after = $shellSig; patchedAt = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    })
  }
} else {
  if (-not $html.Contains('</body>')) {
    Write-Host '_shell.html 结构异常，未找到 </body>，已中止。' -ForegroundColor Red
    exit 1
  }
  $origName = '_shell.html.orig-' + $shellSig.sha256.Substring(0, 16)
  if (-not (Test-Path (Join-Path $stateDir $origName))) { Copy-Item $shell (Join-Path $stateDir $origName) }
  Set-FileAtomically $shell ($html.Replace('</body>', $shellTag + '</body>'))
  Add-ManifestEntry $pending 'files' $shellRel ([pscustomobject]@{
    kind = 'file'; original = $origName; inject = $shellTag; revert = $shellTag
    before = $shellSig; after = (Get-Signature $shell); patchedAt = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
  })
  Write-Host '补丁已注入。'
}

$assets = Join-Path $renderer 'assets'
$searchPatched = $false
Get-ChildItem -Path $assets -Filter 'index-*.js' -File -ErrorAction SilentlyContinue | ForEach-Object {
  $file = $_.FullName
  $text = [System.IO.File]::ReadAllText($file)
  $rel = 'renderer\assets\' + $_.Name
  $sig = Get-Signature $file
  if ($text.Contains($newSearch)) {
    $searchPatched = $true
    if (-not (Test-KnownSha $pending 'files' $rel $sig.sha256 $true) -and -not (Test-KnownSha $manifest 'files' $rel $sig.sha256 $true)) {
      Add-ManifestEntry $pending 'files' $rel ([pscustomobject]@{
        kind = 'file'; original = $null; inject = $newSearch; revert = $oldSearch
        before = $sig; after = $sig; patchedAt = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
      })
      Write-Host '中文搜索已启用（文件随客户端更新过），按现状登记。'
    } else {
      Write-Host '中文搜索已启用，跳过。'
    }
    return
  }
  if ($text.Contains($oldSearch)) {
    $origName = $_.Name + '.orig-' + $sig.sha256.Substring(0, 16)
    if (-not (Test-Path (Join-Path $stateDir $origName))) { Copy-Item $file (Join-Path $stateDir $origName) }
    Set-FileAtomically $file ($text.Replace($oldSearch, $newSearch))
    Add-ManifestEntry $pending 'files' $rel ([pscustomobject]@{
      kind = 'file'; original = $origName; inject = $newSearch; revert = $oldSearch
      before = $sig; after = (Get-Signature $file); patchedAt = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    })
    $searchPatched = $true
    Write-Host '已启用中文搜索。'
  }
}
if (-not $searchPatched) {
  Write-Host '未找到设置搜索函数，中文搜索未启用（界面翻译不受影响）。' -ForegroundColor Yellow
}

# 4) 原生菜单（需要 Node.js）：由 patch-asar.js 自己维护 asars 条目
$asarScript = Join-Path $PSScriptRoot 'tools\patch-asar.js'
if ((Test-Path $asarScript) -and (Get-Command node -ErrorAction SilentlyContinue)) {
  & node $asarScript $installDir
  if ($LASTEXITCODE -ne 0) {
    Write-Host '原生菜单汉化未完成，已跳过（界面翻译不受影响）。' -ForegroundColor Yellow
  }
} else {
  Write-Host '未检测到 Node.js，跳过原生菜单汉化（界面翻译不受影响）。' -ForegroundColor Yellow
}

# 5) 合并写盘：以磁盘清单为准，叠加本次条目，避免覆盖 patch-asar 刚写入的记录
$final = Read-Manifest $manifestPath
foreach ($e in $pending.files.PSObject.Properties) {
  Add-ManifestEntry $final 'files' $e.Name $e.Value
}
$added = @('renderer\capy-zh')
foreach ($a in $final.added) { if ($added -notcontains $a) { $added += $a } }
$final | Add-Member -NotePropertyName 'added' -NotePropertyValue $added -Force
$final | Add-Member -NotePropertyName 'updatedAt' -NotePropertyValue ((Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')) -Force
Write-Manifest $manifestPath $final
Write-Host "清单已记录：$manifestPath"
Write-Host '完成。请重启 Capy 客户端生效。' -ForegroundColor Green
