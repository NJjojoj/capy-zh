// 汉化主进程原生菜单（原生右键菜单、窗口菜单、托盘菜单等）
// 用法：node tools/patch-asar.js <Capy 安装目录> [--force]
// 特性：全程在临时目录作业；打包产物先校验再原子替换；原始 app.asar 只备份一次并记录清单，供 uninstall.ps1 精确回滚。
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const { execFileSync } = require('child_process');

const argv = process.argv.slice(2);
const force = argv.includes('--force');
const installDir = argv.find((a) => !a.startsWith('--'));
if (!installDir) {
  console.error('缺少安装目录参数');
  process.exit(1);
}

const res = path.join(installDir, 'resources');
const asarPath = path.join(res, 'app.asar');
const stateDir = path.join(res, 'capy-zh');
const manifestPath = path.join(stateDir, 'manifest.json');
const tmpDir = path.join(stateDir, 'tmp-' + crypto.randomBytes(6).toString('hex'));
const newAsar = path.join(stateDir, 'app.asar.new');
const npx = process.platform === 'win32' ? 'npx.cmd' : 'npx';

function die(msg) {
  console.error(msg);
  try {
    fs.rmSync(tmpDir, { recursive: true, force: true });
    fs.rmSync(newAsar, { force: true });
  } catch (e) {
    /* 下次运行继续清理 */
  }
  process.exit(1);
}

function sha256(file) {
  return crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');
}

function signature(file) {
  const st = fs.statSync(file);
  return { size: st.size, mtimeMs: Math.round(st.mtimeMs), sha256: sha256(file) };
}

function readManifest() {
  try {
    return JSON.parse(fs.readFileSync(manifestPath, 'utf8'));
  } catch (e) {
    return { version: 2, asars: {}, files: {} };
  }
}

function writeManifest(m) {
  // 原子写：先落临时文件再改名，避免写到一半断电留下半截清单。
  const tmp = manifestPath + '.tmp-' + process.pid;
  fs.writeFileSync(tmp, JSON.stringify(m, null, 2));
  try {
    fs.renameSync(tmp, manifestPath);
  } catch (e) {
    try { fs.rmSync(tmp, { force: true }); } catch (e2) { /* 忽略 */ }
    throw e;
  }
}

function cleanup() {
  for (const p of [tmpDir, newAsar]) {
    try {
      fs.rmSync(p, { recursive: true, force: true });
    } catch (e) {
      /* 交给下次运行清理 */
    }
  }
  // 顺手清掉上次中断留下的临时目录，但绝不动 app.asar.orig-* 备份。
  try {
    for (const name of fs.readdirSync(stateDir)) {
      if (name.startsWith('tmp-') || name.startsWith('verify-')) {
        fs.rmSync(path.join(stateDir, name), { recursive: true, force: true });
      } else if (name.startsWith('manifest.json.tmp-')) {
        // 上次写清单中断留下的临时文件（正常改名后不会存在）
        fs.rmSync(path.join(stateDir, name), { force: true });
      }
    }
  } catch (e) {
    /* stateDir 尚未创建时忽略 */
  }
}

function runAsar(args) {
  if (asarCli) {
    return execFileSync(process.execPath, [asarCli, ...args], {
      stdio: ['ignore', 'pipe', 'pipe'],
      maxBuffer: 64 * 1024 * 1024,
    });
  }
  return execFileSync(npx, ['--yes', '@electron/asar', ...args], {
    stdio: ['ignore', 'pipe', 'pipe'],
    shell: process.platform === 'win32',
    maxBuffer: 64 * 1024 * 1024,
  });
}

function resolveAsarCli() {
  const candidates = [];
  if (process.env.CAPY_ZH_ASAR_CLI) candidates.push(process.env.CAPY_ZH_ASAR_CLI);
  const roots = [__dirname, process.cwd(), installDir];
  for (const r of roots) {
    try {
      candidates.push(require.resolve('@electron/asar/bin/asar.js', { paths: [r] }));
    } catch (e) {
      /* 该位置没装，继续找下一个 */
    }
  }
  for (const c of candidates) {
    try {
      if (c && fs.existsSync(c)) return c;
    } catch (e) {
      /* 忽略不可读路径 */
    }
  }
  return null;
}

const asarCli = resolveAsarCli();

if (!fs.existsSync(asarPath)) die('找不到 app.asar：' + asarPath);

// app.asar 被占用说明客户端还在运行，替换会失败，先要求退出。
try {
  const h = fs.openSync(asarPath, 'r+');
  fs.closeSync(h);
} catch (e) {
  die('app.asar 正被占用，请先完全退出 Capy（含托盘图标）后重试。');
}

const sig = signature(asarPath);
fs.mkdirSync(stateDir, { recursive: true });
const manifest = readManifest();
manifest.asars = manifest.asars || {};
manifest.files = manifest.files || {};
const known = Object.values(manifest.asars);
if (!force) {
  const done = [];
  for (const e of known) {
    if (e && e.before && e.before.sha256) done.push(e.before.sha256);
    if (e && e.after && e.after.sha256) done.push(e.after.sha256);
  }
  if (done.includes(sig.sha256)) {
    console.log('原生菜单已是汉化版本，跳过。');
    cleanup();
    process.exit(0);
  }
}

// 上次中断留下的半成品先清掉，避免把半状态当成已安装。
cleanup();

let patched = 0;
let failed = 0;
try {
  runAsar(['extract', asarPath, tmpDir]);
  const mainFile = path.join(tmpDir, 'out', 'main', 'main.js');
  if (!fs.existsSync(mainFile)) die('app.asar 结构不符合预期（缺少 out/main/main.js）');

  let s = fs.readFileSync(mainFile, 'utf8');
  const before = s;

  // 静态标签：同时兼容源码里的 "\u2026" 转义与真实省略号字符。
  const map = {
    'Actual Size': '实际大小',
    'Add a Computer\\u2026': '添加电脑…',
    'Back': '后退',
    'Check for Updates': '检查更新',
    'Close Other Tabs': '关闭其他标签页',
    'Close Tab': '关闭标签页',
    'Close Window': '关闭窗口',
    'Command': '命令',
    'Computer Use': '电脑操作',
    'Config': '配置',
    'Continue': '继续',
    'Copy Link': '复制链接',
    'Copy URL': '复制 URL',
    'File': '文件',
    'Forward': '前进',
    'History': '历史',
    'Keep waiting': '继续等待',
    'Later': '稍后',
    'New Tab': '新建标签页',
    'New Thread': '新建会话',
    'New Window': '新建窗口',
    'No Guesses Found': '没有拼写建议',
    'Open in Capy browser': '在 Capy 浏览器中打开',
    'Pair with Your Other Computer\\u2026': '与你的另一台电脑配对…',
    'Permissions granted': '已授予权限',
    'Preferences': '偏好设置',
    'Quit': '退出',
    'Relaunch Capy': '重新启动 Capy',
    'Reload window': '重新加载窗口',
    'Reopen Closed Tab': '重新打开关闭的标签页',
    'Show logs': '显示日志',
    'View all threads\\u2026': '查看所有会话…',
    'View': '视图',
    'Window': '窗口',
    'Zoom In': '放大',
    'Zoom Out': '缩小',
  };
  const miss = [];
  for (const [en, zh] of Object.entries(map)) {
    const variants = [...new Set([en, en.replace(/\\u([0-9a-fA-F]{4})/g, (_, h) => String.fromCharCode(parseInt(h, 16)))])];
    const re = new RegExp('label:\\s*(")(?:' + variants.map((v) => v.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('|') + ')"', 'g');
    let hit = false;
    s = s.replace(re, (whole) => {
      hit = true;
      return 'label: "' + zh + '"';
    });
    if (hit) patched++;
    else miss.push(en);
  }

  // 动态标签：模板字符串里的变量名会随版本混淆变化，用结构匹配而不是写死变量名。
  // 每条规则都用分组捕获 ${…} 原始表达式，to 里的 $1 由替换函数原样拼回译文。
  const dynamic = [
    { re: /label:\s*`Grant (\$\{[^`]*\})(?:\\u2026|…)`/, to: 'label: `授予 $1…`' },
    { re: /label:\s*`Quit \$\{([^`]*)\}`/, to: 'label: `退出 ${$1}`' },
    { re: /label:\s*`Tab \$\{([^`]*)\}`/, to: 'label: `标签页 ${$1}`' },
  ];
  for (const d of dynamic) {
    if (!d.re.test(s)) {
      miss.push(d.re.source);
      continue;
    }
    s = s.replace(d.re, (whole, expr) => d.to.replace('$1', () => expr));
    patched++;
  }

  // 编辑类菜单走 role，不带 label；按结构补 label，缩进不写死。
  const roles = [
    ['cut', '剪切'],
    ['copy', '复制'],
    ['paste', '粘贴'],
    ['selectAll', '全选'],
  ];
  for (const [role, zh] of roles) {
    const re = new RegExp('\\{(\\s*)role:\\s*"' + role + '",?(\\s*)(enabled:[^,}\\n]+,?)?(\\s*)\\}', 'g');
    const before2 = s;
    s = s.replace(re, (whole, a, b, c, d) => {
      if (/label:/.test(whole)) return whole;
      const tail = c ? ',' + c.replace(/,\s*$/, '') : '';
      return '{' + a + 'role: "' + role + '",' + a + 'label: "' + zh + '"' + tail + d + '}';
    });
    if (s !== before2) patched++;
    else miss.push('role:' + role);
  }
  const inlineCopy = '[{ role: "copy" }]';
  if (s.includes(inlineCopy)) {
    s = s.split(inlineCopy).join('[{ role: "copy", label: "复制" }]');
    patched++;
  }

  if (s === before) die('没有命中任何原生菜单标签，已中止，未修改 app.asar。');
  if (miss.length) console.log('未命中标签（该版本不存在或已汉化）：' + miss.join(', '));

  fs.writeFileSync(mainFile, s);
  runAsar(['pack', tmpDir, newAsar]);

  // 打包产物先整体回读校验，确认补丁真的落在新 asar 里，再碰原文件。
  const verifyDir = path.join(stateDir, 'verify-' + crypto.randomBytes(4).toString('hex'));
  let verifyErr = null;
  try {
    runAsar(['extract', newAsar, verifyDir]);
    const packed = fs.readFileSync(path.join(verifyDir, 'out', 'main', 'main.js'), 'utf8');
    if (!/label:\s*"关闭标签页"/.test(packed)) verifyErr = '补丁未出现在打包结果中';
  } catch (e) {
    verifyErr = e && e.message ? e.message : String(e);
  }
  fs.rmSync(verifyDir, { recursive: true, force: true });
  if (verifyErr) die('打包结果校验失败，已中止，未修改 app.asar：' + verifyErr);

  // 按版本签名各留一份纯净原件：升级后回滚只还原对应版本，不会把旧版塞回去。
  const origName = 'app.asar.orig-' + sig.sha256.slice(0, 16);
  const origFile = path.join(stateDir, origName);
  if (!fs.existsSync(origFile)) fs.copyFileSync(asarPath, origFile);

  const quarantined = asarPath + '.replacing';
  fs.renameSync(asarPath, quarantined);
  try {
    fs.renameSync(newAsar, asarPath);
    fs.rmSync(quarantined, { force: true });
  } catch (e) {
    if (!fs.existsSync(asarPath) && fs.existsSync(quarantined)) fs.renameSync(quarantined, asarPath);
    die('替换 app.asar 失败，已回滚到原文件：' + e.message);
  }

  manifest.asars[sig.sha256] = {
    kind: 'asar',
    original: origName,
    before: sig,
    after: signature(asarPath),
    patchedAt: new Date().toISOString(),
  };
  writeManifest(manifest);
  console.log('原生菜单已汉化（应用了 ' + patched + ' 组替换）。');
} catch (e) {
  if (e && e.message) console.error('原生菜单汉化失败：' + e.message);
  process.exitCode = 1;
} finally {
  cleanup();
}
