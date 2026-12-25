// 汉化主进程原生菜单（右键菜单、托盘、窗口菜单等）
// 用法：node tools/patch-asar.js <Capy 安装目录>
const fs = require('fs'), path = require('path'), os = require('os'), { execFileSync } = require('child_process');
const installDir = process.argv[2];
if (!installDir) { console.error('缺少安装目录参数'); process.exit(1); }
const res = path.join(installDir, 'resources');
const asarPath = path.join(res, 'app.asar');
const bakPath = path.join(res, 'app.asar.bak');
if (!fs.existsSync(asarPath)) { console.error('找不到 app.asar：' + asarPath); process.exit(1); }
if (fs.existsSync(bakPath)) { console.log('app.asar 已打过补丁，跳过。'); process.exit(0); }
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'capy-zh-asar-'));
const npx = process.platform === 'win32' ? 'npx.cmd' : 'npx';
const run = (args) => execFileSync(npx, ['--yes', '@electron/asar', ...args], { stdio: 'pipe', shell: process.platform === 'win32' });
run(['extract', asarPath, tmp]);
const mainFile = path.join(tmp, 'out', 'main', 'main.js');
if (!fs.existsSync(mainFile)) { console.error('app.asar 结构不符合预期'); process.exit(1); }
let s = fs.readFileSync(mainFile, 'utf8');
const map = {
  'Actual Size': '实际大小', 'Add a Computer\\u2026': '添加电脑…', 'Back': '后退', 'Check for Updates': '检查更新',
  'Close Other Tabs': '关闭其他标签页', 'Close Tab': '关闭标签页', 'Close Window': '关闭窗口', 'Command': '命令',
  'Computer Use': '电脑操作', 'Config': '配置', 'Continue': '继续', 'Copy Link': '复制链接', 'Copy URL': '复制 URL',
  'File': '文件', 'Forward': '前进', 'History': '历史', 'Keep waiting': '继续等待', 'Later': '稍后',
  'New Tab': '新建标签页', 'New Thread': '新建会话', 'New Window': '新建窗口', 'No Guesses Found': '没有拼写建议',
  'Open in Capy browser': '在 Capy 浏览器中打开', 'Pair with Your Other Computer\\u2026': '与你的另一台电脑配对…',
  'Permissions granted': '已授予权限', 'Preferences': '偏好设置', 'Quit': '退出', 'Relaunch Capy': '重新启动 Capy',
  'Reload window': '重新加载窗口', 'Reopen Closed Tab': '重新打开关闭的标签页', 'Service': '服务', 'Show logs': '显示日志',
  'View all threads\\u2026': '查看所有会话…', 'View': '视图', 'Window': '窗口', 'Zoom In': '放大', 'Zoom Out': '缩小'
};
let n = 0;
for (const [en, zh] of Object.entries(map)) {
  const re = new RegExp('label: "' + en.replace(/[.*+?^${}()|[\]\\]/g, '\\$&') + '"', 'g');
  const before = s;
  s = s.replace(re, 'label: "' + zh + '"');
  if (s !== before) n++;
}
s = s.replace('label: `Grant ${DE(n, process.getSystemVersion())}\\u2026`', 'label: `授予 ${DE(n, process.getSystemVersion())}…`');
s = s.replace('label: `Quit ${i.productName}`', 'label: `退出 ${i.productName}`');
s = s.replace('label: `Tab ${l}`', 'label: `标签页 ${l}`');
s = s.replace('{\n      role: "cut",\n      enabled: e.editFlags.canCut\n    }', '{\n      role: "cut",\n      label: "剪切",\n      enabled: e.editFlags.canCut\n    }');
s = s.replace('{\n      role: "copy",\n      enabled: e.editFlags.canCopy\n    }', '{\n      role: "copy",\n      label: "复制",\n      enabled: e.editFlags.canCopy\n    }');
s = s.replace('{\n      role: "paste",\n      enabled: e.editFlags.canPaste\n    }', '{\n      role: "paste",\n      label: "粘贴",\n      enabled: e.editFlags.canPaste\n    }');
s = s.replace('{\n      role: "selectAll",\n      enabled: e.editFlags.canSelectAll\n    }', '{\n      role: "selectAll",\n      label: "全选",\n      enabled: e.editFlags.canSelectAll\n    }');
s = s.replace('[{ role: "copy" }]', '[{ role: "copy", label: "复制" }]');
fs.writeFileSync(mainFile, s);
const outAsar = path.join(tmp, 'app.asar.new');
run(['pack', tmp, outAsar]);
fs.copyFileSync(asarPath, bakPath);
fs.copyFileSync(outAsar, asarPath);
fs.rmSync(tmp, { recursive: true, force: true });
console.log('原生菜单已汉化（替换了 ' + n + ' 个标签）。');
