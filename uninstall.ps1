# Capy 中文界面补丁：卸载 / 回滚
# 用法：powershell -ExecutionPolicy Bypass -File .\uninstall.ps1
# 说明：优先还原 manifest.json 登记的原件；原件缺失或文件已被客户端更新时，
#       只做“摘掉我们注入的那一段”的可逆操作，绝不把旧版本文件塞回去。
$ErrorActionPreference = 'Stop'

function Find-CapyResources {
  $candidates = @()
  $candidates += (Join-Path $env:LOCALAPPDATA 'Programs\Capy\resources')
  $candidates += 'D:\Apps\Capy\resources'
  $candidates += 'C:\Program Files\Capy\resources'
  $candidates += 'C:\Program Files (x86)\Capy\resources'
  try {
    Get-ChildItem 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue | ForEach-Object {
      $p = Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue
      if ($p.DisplayName -like 'Capy*' -and $p.InstallLocation) { $candidates += (Join-Path $p.InstallLocation 'resources') }
    }
  } catch {}
  try {
    $proc = Get-Process -Name 'Capy' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($proc -and $proc.Path) { $candidates += (Join-Path (Split-Path $proc.Path -Parent) 'resources') }
  } catch {}
  foreach ($c in ($candidates | Where-Object { $_ } | Select-Object -Unique)) {
    if (Test-Path (Join-Path $c 'renderer\_shell.html')) { return $c }
  }
  return $null
}

function Test-CapyRunning($resourcesDir) {
  # 只认目标安装目录下的 Capy 进程：占用待还原文件的正是它们；其他安装副本不算。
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

function Get-Sha256($path) {
  $bytes = [System.IO.File]::ReadAllBytes($path)
  $hash = [System.Security.Cryptography.SHA256]::Create()
  try { return ([System.BitConverter]::ToString($hash.ComputeHash($bytes)) -replace '-','').ToLowerInvariant() }
  finally { $hash.Dispose() }
}

function Set-FileAtomically($target, $text) {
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

function Restore-Original($livePath, $origPath) {
  if (-not (Test-Path $origPath)) { return $false }
  $tmp = Join-Path (Split-Path $livePath -Parent) ('.capy-zh-restore-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
  Copy-Item -LiteralPath $origPath -Destination $tmp -Force
  Move-Item -LiteralPath $tmp -Destination $livePath -Force
  Remove-Item -LiteralPath $origPath -Force
  return $true
}

$res = Find-CapyResources
if (-not $res) {
  Write-Host '找不到 Capy 客户端目录，未做任何改动。' -ForegroundColor Red
  exit 1
}
if (Test-CapyRunning $res) {
  Write-Host '检测到 Capy 正在运行：请完全退出 Capy（含托盘图标）后重新运行本脚本，本次未做任何改动。' -ForegroundColor Yellow
  exit 1
}
$stateDir = Join-Path $res 'capy-zh'
$manifestPath = Join-Path $stateDir 'manifest.json'
$renderer = Join-Path $res 'renderer'
$shellTag = '<script src="/capy-zh/capy-zh.js"></script>'
$oldSearch = 'let r=e=>{let t=e.toLowerCase();return n.every(e=>t.includes(e))}'
$newSearch = 'let r=e=>{let t=e.toLowerCase();let z=window.__capyZhHaystack?window.__capyZhHaystack(e):``;return n.every(e=>t.includes(e)||z.includes(e))}'
$restored = 0
$kept = 0
$manifest = $null
if (Test-Path $manifestPath) {
  try { $manifest = Get-Content $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json }
  catch { Write-Host '清单无法解析，改用按标记摘除的可逆回滚。' -ForegroundColor Yellow }
}

# 1) app.asar
$asarPath = Join-Path $res 'app.asar'
if (Test-Path $asarPath) {
  $live = Get-Sha256 $asarPath
  $hit = $null
  if ($manifest -and $manifest.asars) {
    foreach ($e in $manifest.asars.PSObject.Properties) {
      if ($e.Value.after -and $e.Value.after.sha256 -eq $live) { $hit = $e.Value; break }
    }
  }
  if ($hit -and $hit.original) {
    if (Restore-Original $asarPath (Join-Path $stateDir $hit.original)) {
      Write-Host '已还原 app.asar。'
      $restored++
    }
  } elseif ($manifest) {
    Write-Host 'app.asar 不是本补丁登记的版本（可能已随客户端更新），保持现状。' -ForegroundColor Yellow
    $kept++
  } else {
    # 无清单：只有确认是旧版脚本产物（存在同名 .bak 且当前 asar 含汉化标签）才还原
    $legacyBak = Join-Path $res 'app.asar.bak'
    if (Test-Path $legacyBak) {
      $bakHasZh = ((Get-Content $legacyBak -Raw) -match '关闭标签页')
      if (-not $bakHasZh) {
        if (Restore-Original $asarPath $legacyBak) {
          Write-Host '已按旧版备份还原 app.asar。'
          $restored++
        }
      } else {
        Write-Host '旧版 app.asar.bak 本身已含汉化，跳过覆盖。' -ForegroundColor Yellow
        $kept++
      }
    }
  }
}

# 2) renderer 文件：优先还原原件，否则摘除注入片段
function Revert-TextFile($livePath, $entry) {
  $text = [System.IO.File]::ReadAllText($livePath)
  $changed = $false
  if ($entry -and $entry.inject -and $text.Contains($entry.inject)) {
    $text = $text.Replace($entry.inject, '')
    $changed = $true
  }
  if ($text.Contains($shellTag)) { $text = $text.Replace($shellTag, ''); $changed = $true }
  if ($text.Contains($newSearch)) { $text = $text.Replace($newSearch, $oldSearch); $changed = $true }
  if ($changed) { Set-FileAtomically $livePath $text }
  return $changed
}

$done = @()
if ($manifest -and $manifest.files) {
  foreach ($e in $manifest.files.PSObject.Properties) {
    $rel = $e.Name
    $entry = $e.Value
    $livePath = Join-Path $res ($rel -replace '\\','\')
    if (-not (Test-Path $livePath)) {
      Write-Host "跳过（文件已不存在）：$rel" -ForegroundColor Yellow
      $kept++
      continue
    }
    $live = Get-Sha256 $livePath
    if ($entry.original -and $entry.after -and $entry.after.sha256 -eq $live) {
      if (Restore-Original $livePath (Join-Path $stateDir $entry.original)) {
        Write-Host "已还原：$rel"
        $restored++
        $done += $rel
        continue
      }
    }
    if (Revert-TextFile $livePath $entry) {
      Write-Host "已摘除注入：$rel"
      $restored++
    } else {
      Write-Host "无需处理：$rel"
    }
    $done += $rel
  }
}

# 3) 无清单时，扫一遍 renderer 里仍带标记的文件
if (-not $manifest) {
  $shell = Join-Path $renderer '_shell.html'
  if ((Test-Path $shell) -and ([IO.File]::ReadAllText($shell)).Contains($shellTag)) {
    [void](Revert-TextFile $shell $null)
    Write-Host '已摘除注入：renderer\_shell.html'
    $restored++
  }
  Get-ChildItem (Join-Path $renderer 'assets') -Filter 'index-*.js' -File -ErrorAction SilentlyContinue | ForEach-Object {
    if (([IO.File]::ReadAllText($_.FullName)).Contains($newSearch)) {
      [void](Revert-TextFile $_.FullName $null)
      Write-Host ("已摘除注入：renderer\assets\" + $_.Name)
      $restored++
    }
  }
  # 旧版遗留的 .bak：确认其内容不含我们的标记时才敢当作原件
  Get-ChildItem $renderer -Recurse -File -Filter '*.bak' -ErrorAction SilentlyContinue | ForEach-Object {
    $bak = $_.FullName
    $live = $bak -replace '\.bak$',''
    if ((Test-Path $live) -and -not (([IO.File]::ReadAllText($bak)).Contains($shellTag) -or ([IO.File]::ReadAllText($bak)).Contains($newSearch))) {
      Copy-Item $bak $live -Force
      Remove-Item $bak -Force
      Write-Host ('已按备份还原：' + $bak)
      $restored++
    } else {
      Remove-Item $bak -Force
      Write-Host ('备份含汉化痕迹，已删除而不用于还原：' + $bak) -ForegroundColor Yellow
    }
  }
}

# 4) 删除我们新增的目录
$zhDir = Join-Path $renderer 'capy-zh'
if (Test-Path $zhDir) {
  Remove-Item $zhDir -Recurse -Force
  Write-Host '已删除注入目录 renderer\capy-zh。'
}
if (Test-Path $stateDir) {
  Remove-Item $stateDir -Recurse -Force
  Write-Host '已删除状态目录 resources\capy-zh。'
}

if ($restored -eq 0 -and $kept -eq 0) { Write-Host '没有需要还原的改动。' }
Write-Host '完成。请重启 Capy 客户端生效。' -ForegroundColor Green
