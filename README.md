# Capy 桌面客户端汉化

把 Capy 桌面客户端（Windows）的界面换成中文的运行时翻译层。不改业务代码，随时可还原。

> 非官方项目，与 Scrapybara / Capy 没有任何关联，也未获其认可。Capy 是其各自权利人的商标。

## 效果

- 主界面、侧边栏、会话页、设置各页、@ 菜单、技能列表、弹窗、自动化、Slack 快捷键、用量与账单、云盘、审核设置等已汉化
- 原生菜单（右键的剪切/复制/粘贴/全选、复制链接、托盘与窗口菜单）也已汉化（需要本机有 Node.js，安装脚本会自动处理）
- 词典 8166 条，另有 105 条动态规则处理带变量的句子（如「自 6:07 起排队」「3 个文件夹」）
- 设置搜索支持中文关键词
- 只翻译界面文本，不动代码块、输入框内容、终端输出

## 安装

1. 下载本仓库，解压到任意目录
2. 右键 `install.ps1` → 使用 PowerShell 运行，或在 PowerShell 里执行：

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

3. 重启 Capy 客户端

脚本会自动查找 Capy 安装目录（支持默认的 `%LOCALAPPDATA%\Programs\Capy` 和自定义目录如 `D:\Apps\Capy`），备份原始文件后注入翻译脚本。

## 卸载

```powershell
powershell -ExecutionPolicy Bypass -File .\uninstall.ps1
```

会还原备份文件并删除翻译脚本，重启客户端即可回到英文原版。

## 更新后失效怎么办

Capy 自动更新会覆盖 `resources\renderer`，补丁会失效。重新运行一次 `install.ps1` 即可。

## 支持我

这个项目免费开源，如果它帮你省了时间，欢迎打赏支持我继续维护和补词条。

**微信支付**：扫码即可

<img src="assets/donate-qr.jpg" alt="微信支付收款码" width="280">

- 爱发电：https://ifdian.net/a/Njduan
- GitHub Sponsors：<!-- 填你的 GitHub Sponsors 链接 -->

打赏完全自愿，不影响任何功能。也欢迎直接提 issue 反馈没翻译到的地方，附截图最好。

## 说明

- 翻译层是运行时注入的脚本，通过词典匹配替换页面文本，未命中时回退英文，不影响使用
- 词典由社区整理，可能有遗漏或不准确的地方，欢迎 PR
- 本项目仅包含自己的脚本和词典，不包含 Capy 的任何程序文件

## 许可证

MIT
