# CleanerSouGouIME

[![License: AGPL-3.0](https://img.shields.io/badge/License-AGPL--3.0-blue.svg)](LICENSE)
[![GitHub release](https://img.shields.io/github/v/release/madlaxcb/CleanerSouGouIME)](https://github.com/madlaxcb/CleanerSouGouIME/releases)

> **全网最强搜狗输入法** · 非官方、开源、可选择的搜狗输入法纯净安装器（基于 `Kldxst/CleanerSouGouIME` 维护并完成安全加固与缺陷修复）。
>
> **默认精简**：账号、广告、推广、皮肤盒子入口、自动更新、搜索候选、遥测、非必要后台集成。
>
> **默认保留**：核心输入、词库、补全、联想、智能人名、设置与修复工具。

CleanerSouGouIME 不是一个“破解版”，也不分发任何搜狗二进制文件。它调用官方搜狗输入法安装包完成 IME 注册，然后按用户勾选删除可选模块、清理推广/后台集成，并写入保守的纯净默认值。

---

## 1. 为什么需要它

官方搜狗输入法 16.11 安装包（`sogou_pinyin_guanwang16.11.exe`）的安装界面**没有组件选择页**：

- 安装脚本只有一个 `Section`；
- 9 个 `.scpf` 组件包全部交给 `SogouComMgr.exe -installdoall` 安装；
- 工具箱、云代理、更新器、遥测、商业推广、应用盒子等模块默认全部落盘；
- 安装器还会写入服务、开机自启、9 条防火墙例外、5 条 IE 提升策略、桌面/开始菜单推广快捷方式。

所以“纯净版”不能靠取消勾选完成，必须改包或在安装后清理。本项目选择后者：**保留官方安装引擎的兼容性，安装后按选择精确删除**，风险最低、可维护性最好。

## 2. 功能

### 2.0 自动下载 / 本地选择 / 安全校验

- **自动检测已安装**：同时查询 32/64 位注册表视图 `HKLM\Software\SogouInput` 的 `Version` 与安装目录，**动态探测实际版本子目录**（不再写死 `16.11.0.6387`，自动适配其他 16.x 版本），检查 `Resource.dll` 与 `SogouExe.exe`（不再要求 `SGMyInput.exe`，已删原生 UI 重跑也不会误判损坏）；若已安装，**跳过下载/官方安装**，直接进入组件精简；
- **自动下载与域名白名单**：lite 版默认从搜狗官方 CDN 下载安装包，签名 URL 过期时自动抓取 `https://shurufa.sogou.com/windows` 上的最新 `sogou_pinyin_guanwang*.exe` 链接；强制要求 `https://` 且目标主机位于官方白名单（`sogou.com` / `gtimg.com` / `qq.com`）；
- **Authenticode 数字签名校验**：无论是自动下载、本地选择还是内嵌 full 安装包，执行前均强制校验体积、PE `MZ` 头以及 **搜狗/腾讯有效 Authenticode 数字签名**（校验失败不会删除用户本地文件），防止非官方或被篡改的可执行文件在管理员权限下运行；
- **防参数注入与路径规范化**：安装目录与下载地址自动去除尾随反斜杠并拒绝非法引号/空白字符，避免命令行参数解析错位或注入。

### 2.1 可选组件

安装界面提供以下勾选项（默认全部不勾选）：

| 组件 | uid | 默认 | 说明 |
|---|---:|---|---|
| 手写输入 | 1012 | 关 | HandInput 手写内核 |
| 图片表情 | 1010 | 关 | PicFace 表情包 |
| Flash 皮肤引擎 | 1014 | 关 | 旧 Flash 皮肤，已 EOL |
| 智能工具 / 汪仔 / 文件搜索 | 1036 | 关 | IChat、腾讯电脑管家文件搜索库 |
| PDF / 商业中心 | 1038/1039 | 关 | PDF 阅读/转换、右键菜单、5 个 MSIX |
| 游戏中心 | 1040 | 关 | 游戏入口 |
| 桌面宠物 | 1043 | 关 | isgpet |
| 系统美化 | 1049 | 关 | SystemBeautify |
| 颜文字 | — | 关 | SGKaomoji |
| 屏幕截图 | — | 关 | screencapture |
| 语音 / OCR / 工具箱 | — | 关 | SGSmartAssistant、SGSpeechManage |
| 皮肤推荐资源 | — | 保留 | skin_recommend.cupf、skin_btn_tips.cupf（随 SGMyInput 设置页保留；勾选“删除原生 UI”时才删） |
| 云输入 / 云候选 | — | 关 | SogouCloud、networkbase |
| 账户同步 | — | 关 | userNetSchedule |
| 搜索候选 | — | 关 | SearchCand |
| 自动更新 / P2P | — | 关 | PinyinUp、SGDownload、shiply、torrent |
| 遥测 / 崩溃反馈 | — | 关 | beacon、qimei、Sogoulog、crashrpt、bugly |
| 广告 / 推广 / 皮肤推荐 | — | 关 | SGBizLauncher、SGWebRender、AppBox |

### 2.2 性能净化（默认开启）

- **保留**输入法保活服务 `SogouSvc`（`Sogou Pinyin Service`）；如果官方安装器把它置为停止，安装完成后尝试启动；
- **保留**开机自启 `SogouPyPreloader`、`ImeGuardCom`、`SgImeGuard`（默认开启，可在“纯净设置”里关闭）；
- **保留** `SogouImeMgr` 计划任务和 `SogouImeBroker.exe`，避免输入法从语言栏消失；
- 删除 9 条防火墙程序例外；
- 删除 5 条 IE 低权限提升策略；
- 删除桌面 `搜狗皮肤盒子` 快捷方式；保留 `搜狗输入法修复器`；
- 删除开始菜单里的推广链接、皮肤盒子；保留设置向导、修复器、设置、输入法管理器；
- 删除 `HKLM\Software\SogouExtension`、`HKCU\Software\SogouInput.store.user`、`HKCU\Software\SogouInput\ErrorReport` 等非必要键；
- 写入纯净默认值：关闭广告调度、输入法弹窗、状态栏皮肤推荐、宠物自动运行、汪仔候选、潘多拉盒子、自动换肤、AI 图片、数据收集、登录提示等，并在 `HKCU\Software\SogouInput.ppup` 中写入 `NewsSwitch=0`、`NewsNewUser=0`、`NewsDisabledEx=1` 关闭新闻推送；
- **精确进程查杀**：清理前仅终止路径归属于搜狗安装目录（或明确搜狗专属前缀）的进程，避免误杀其他软件的通用同名进程。

这些操作会减少后台常驻进程、CEF 云代理、更新器、遥测模块和注册表轮询，从而降低空闲内存与启动负担。**不修改 Sogou 的核心 IME/TSF 二进制**，避免破坏输入稳定性。

### 2.3 默认保留

- `SogouPY.ime` / `SogouPY64.ime`、`SogouTSF.ime` / `SogouTSF64.dll`、`SogouImeBroker.exe`
- `SogouSvc` 服务、`SogouImeMgr` 计划任务、`ImeGuardCom` / `SgImeGuard` 保活项
- `Resource.dll`、`ImeFunc.dll`、`UIPlugin.dll`
- `sgim_*.bin` 系统词库、语言模型、补全/联想数据
- `SGTool.exe` 设置/托盘/输入法管理器
- `SGMyInput.exe` 原生属性设置页（`-page=confignormal`）
- `SGWizard.exe` 默认输入法设置向导
- `SogouImeRepair.exe` 修复器
- `Install64.exe`、`HWSignature.dll`、`ZipLib*.dll`（IME 注册/校验/组件安装所需）
- 开始菜单“设置”“设置向导”“输入法管理器”“修复器”快捷方式
- 默认皮肤与基础配置

### 2.4 可卸载（含防误删保护）

- 安装目录放置 `CleanerSouGouIME-uninstall.exe`，开始菜单创建 **卸载 (纯净版)**；
- 控制面板/设置 → 应用 → 搜狗输入法中已存在的 `UninstallString` / `QuietUninstallString` 会指向它（不向未使用的 64 位/32 位视图写入残缺注册表项），支持静默卸载 `/S`；
- 卸载时自动探测 32/64 位注册表与动态版本目录，先调用官方 `Uninstall.exe`（如果存在），再强制清理残留文件、`SogouSvc` 服务、注册表、快捷方式、防火墙规则、IME 键盘布局和 `System32`/`SysWOW64` 下的搜狗 IME 文件；
- **目录防误删校验**：严格拦截盘符根目录、`Windows`、`Program Files`、桌面、下载、用户目录等危险路径，且仅当目标目录包含搜狗或 CleanerSouGouIME 标志文件时才执行目录删除（独立运行脚本时可传 `-ForceRemoveDir` 显式覆盖），杜绝误删无关文件夹；
- 默认保留用户词库/配置（`%APPDATA%\SogouInput` 等）；需要彻底删除时给 `uninstall.ps1` 传 `-RemoveUserData`。

这样即使官方 `Uninstall.exe` 被误删或损坏，也能卸载。

### 2.5 性能与内存

默认预设会移除以下“重”模块，减少后台进程、CEF 渲染进程、网络轮询和不必要的注册表读写：

- `SogouCloud.exe`（云计算代理 / CEF 页面）
- `SGSmartAssistant.exe`、`SGSpeechManage.dll`、`SogouToolkits*`（工具箱/语音/OCR）
- `SGBizLauncher.exe`、`SGWebRender.exe`（商业推广/内嵌渲染）
- `PinyinUp.exe`、`SGDownload.exe`、`shiply.dll`、`sogou_torrent.dll`（更新/P2P/热更新）
- `beacon_sdk*`、`qimei*`、`Sogoulog*`、`crashrpt.exe`、`bugly\`（遥测/崩溃反馈）
- 非必要的防火墙例外、IE 提升策略（`SogouSvc` 保活服务与 `SogouImeMgr` 计划任务保留）

同时清理 `SogouExtension`、`SogouInput.store.user`、`SogouInput\ErrorReport` 等非必要注册表项，并写入关闭广告/弹窗/搜索候选/云候选/新闻（`SogouInput.ppup`）的默认值。

**保留开机自启**（`SogouPyPreloader`），它可以在“纯净设置”中随时关闭；不修改 `SogouPY.ime`、`SogouTSF64.dll`、`UIPlugin.dll` 等核心二进制，避免破坏输入稳定性。实际内存收益取决于系统、版本和使用场景（是否使用云/工具箱/皮肤）。

### 2.6 原生 UI 与扩展自动下载

**原生 UI**：

- 默认保留原生设置页 `SGMyInput.exe`（这是唯一稳定的属性设置入口），但删除皮肤盒子快捷方式、推广链接、账户/皮肤推荐入口，并关闭广告/弹窗/状态栏推荐等开关；
- 安装器新增可选勾选 **“删除原生设置/个人中心 UI（改用纯净设置）”**：勾选后删除 `SGMyInput.exe` 及皮肤推荐资源，开始菜单“设置”指向 `CleanerSouGouIME 纯净设置`；
- 不会去改 `SGMyInput.exe`、`Resource.dll` 等已签名二进制的内部按钮/标签页——那需要资源补丁，版本一变就失效，而且容易破坏签名和稳定性。

**阻止扩展自动下载**（默认开启）：

- 删除 `Components\SogouComMgr.exe`、`ComponentConfig.ini`、`SuggList*.ini`；
- 删除 `HKLM\Software\SogouComponents` / `WOW6432Node` 组件注册；
- 删除 `%ProgramData%\SogouInput\Components`、`%APPDATA%\SogouInput\Components`、`%LOCALAPPDATA%\SogouInput\Components` 组件缓存；
- 删除 `%TEMP%\*.scpf` 已下载组件包；
- 同时删除 `SogouCloud`、`PinyinUp`、`SGDownload`、`shiply`，切断下载器；
- 可选（默认开启）**“阻止搜狗联网下载扩展”**：该选项与 `CleanSystem` 相互独立，为 `SGTool.exe`、`SogouComMgr.exe`、`SogouCloud.exe`、`PinyinUp.exe`、`SGDownload.exe` 添加 Windows 防火墙出站阻止规则（带 `netsh` 回退），不拦截 `SogouSvc` / `SogouImeBroker` / `SogouExe` 保活进程；若你显式勾选保留了“云输入”或“自动更新”，会自动放行对应程序。

这样 IChat、PDF/商业中心、游戏中心、桌面宠物、系统美化等扩展不会在后台被 `SogouComMgr` 重新拉回来。

## 3. 工作原理

```
┌─────────────────────────────┐
│ CleanerSouGouIME.exe        │
│  · 组件选择 UI              │
│  · 安装路径                 │
│  · 写入 options.ini         │
└──────────────┬──────────────┘
               │ 1. 静默调用
               ▼
┌─────────────────────────────┐
│ 官方 sogou_setup.exe /S /D= │
│  · IME/TSF 注册             │
│  · 服务/快捷方式/组件安装   │
└──────────────┬──────────────┘
               │ 2. 安装完成
               ▼
┌─────────────────────────────┐
│ cleaner.ps1                 │
│  · 删除未选模块/组件        │
│  · 清理防火墙/IE/推广       │
│  · 写入纯净默认值           │
│  · 写日志                   │
└─────────────────────────────┘
```

1. 启动时检测 `HKLM\Software\SogouInput`（含 `WOW6432Node`）的版本与安装目录，并检查核心文件；
2. **已安装**：跳过下载/官方安装，直接进入组件选择，清理现有安装；
3. **未安装**：从内嵌 payload（full）或用户选择的官方安装包（lite）启动官方安装引擎；
4. 官方引擎按原逻辑安装全部内容，保证 IME/TSF 注册、服务、卸载项完整；
5. `cleaner.ps1` 在官方安装结束后运行，按 `options.ini` 删除未选模块、清理系统集成、写入默认值；
6. 全程记录到 `%INSTALLDIR%\CleanerSouGouIME.log`，并在安装目录写入 `CleanerSouGouIME.json` 标记。

## 4. 快速开始

### 4.1 使用 Release（推荐）

1. 到本仓库 **Releases** 下载 `CleanerSouGouIME-lite.exe`；
2. 右键 `CleanerSouGouIME-lite.exe` → **以管理员身份运行**；
3. 如果检测到已安装搜狗输入法，会**跳过下载/官方安装**，直接进入组件选择；
4. 如果是全新安装，在“选择官方安装包”页：
   - 默认勾选 **自动下载官方安装包**（从官方 CDN 下载，失败会自动尝试官网页面解析）；
   - 也可以取消勾选，**选择本地安装包**；工具会校验文件大小、MZ 头和版本信息，但**不严格限制版本**（非 16.11 会提示，仍可继续）；
5. 在“可选组件”页按需勾选，默认预设已经精简账号/广告/推广/皮肤/更新/搜索候选；
6. “性能净化”里默认勾选 **阻止扩展组件自动下载** 和 **阻止搜狗联网下载扩展**；需要彻底删除原生设置 UI 时，可勾选 **删除原生设置/个人中心 UI（改用纯净设置）**；
7. 安装完成后建议重启一次；
8. 开始菜单 → 搜狗输入法 → **纯净设置**：可随时开关“开机自启”“搜索候选”“云输入”“广告/推广”“新闻推送”“遥测”，也可打开输入法设置 / 默认输入法设置向导。

### 4.2 构建 full 单文件版

```powershell
# 需要 NSIS 3.x
.\build.ps1 -Full -OriginalInstaller ..\sogou_pinyin_guanwang16.11.exe
# 输出 dist\CleanerSouGouIME-full.exe（约 225 MB，仅限个人自用，不要分发）
```

### 4.3 构建 lite 版

```powershell
.\build.ps1
# 输出 dist\CleanerSouGouIME-lite.exe（约 150 KB）
```

## 5. 构建要求

| 项目 | 要求 |
|---|---|
| 系统 | Windows 10 / 11（x64 或 ARM64） |
| 编译器 | [NSIS 3.13+](https://nsis.sourceforge.io/)（`makensis.exe`） |
| 运行 | Windows PowerShell 5.1（系统自带） |
| 官方安装包 | 仅 full 构建需要；推荐 16.11.0.6387，其他 16.x 可尝试 |
| 管理员 | 安装时需要（IME/TSF 注册、服务、HKLM） |

构建脚本会自动在 `Program Files (x86)\NSIS`、`Program Files\NSIS` 查找 `makensis.exe`，也可以用 `-NsisPath` 指定。

## 6. 项目结构

```
CleanerSouGouIME/
├─ build.ps1                 # 构建脚本（lite / full / test）
├─ src/
│  ├─ installer.nsi          # NSIS 安装器 UI 与流程
│  ├─ settings.nsi          # “纯净设置”小工具（开机自启等）
│  ├─ uninstall.nsi         # 强制卸载器 UI
│  ├─ cleaner.ps1            # 安装后清理与默认值
│  ├─ download.ps1           # 官方安装包自动下载与校验
│  ├─ uninstall.ps1          # 强制卸载与残留清理
│  ├─ assets/app.ico         # 图标
│  └─ config/
│     ├─ components.json     # 9 个 scpf 组件映射
│     └─ modules.json        # 可选文件/进程/ARM 规则
├─ docs/
│  ├─ DESIGN.md              # 设计说明与选择映射
│  └─ MODULES.md            # 模块/文件对照表
├─ tests/
│  └─ Test-Cleaner.ps1       # 7 组自动化回归测试（清理/卸载/下载安全边界）
└─ .github/workflows/
   ├─ build.yml              # Push/PR 自动测试与 lite 构建
   └─ release.yml            # Tag/手动触发自动打包并发布 GitHub Release
```

## 6.1 v1.0.1 安全加固与修复记录

- **下载与执行安全**：增加 HTTPS + 官方域名白名单校验与腾讯/搜狗 Authenticode 数字签名强制校验；修复安装器路径尾随反斜杠与参数注入隐患；修复选过本地文件再勾回自动下载时跳过下载与校验的问题；
- **卸载器加固**：禁止删除无搜狗特征文件的目录及桌面/下载等危险路径；修复 `uninstall.nsi` 静默卸载（`/S`）相对跳转直接 `Abort` 的缺陷；补全 64 位注册表视图探测与防火墙清理；
- **动态版本适配**：移除全项目对 `16.11.0.6387` 的硬编码依赖，全面支持自动探测搜狗 16.x 任意版本子目录；
- **清理逻辑修复**：修复 `Remove-PathSafe` 兄弟目录前缀越界风险；修复 `-DryRun` 模式误删 `%TEMP%\*.scpf` 的缺陷；解耦 `BlockSogouNetwork` 与 `CleanSystem` 并兼容保留云输入/自动更新；修复 `BizCenter` 漏启 `biz_pdf`（uid 1039）；按进程路径精确查杀避免误杀无关软件；勾选“删除原生设置 UI”后不再弹出误导警告；
- **构建与测试**：修复 `build.ps1` 自定义/绝对 `-OutputDir` 构建失败问题；扩展 `tests/Test-Cleaner.ps1` 至 7 组自动化测试并接入 CI。

## 7. 安全与合规

- 本项目**不包含、不分发**搜狗输入法安装包、DLL、词库、皮肤或任何搜狗二进制；full 构建需要用户自行提供官方安装包，产物仅限个人自用。
- 本项目**不修改**搜狗核心 IME/TSF 二进制，只删除可选文件、清理集成点、写入配置值。
- 修改安装包会破坏官方数字签名；自行构建的 EXE 没有搜狗签名，Windows SmartScreen 可能提示“未知发布者”。
- 搜狗输入法、搜狗、Sogou 是北京搜狗科技发展有限公司/腾讯的商标；本项目与搜狗/腾讯无关联。
- 请遵守《搜狗输入法用户协议》和当地法律；不要对外分发修改版安装包。

## 8. FAQ

**Q：为什么 full 版还是 225 MB？**
A：因为内嵌了官方安装包。官方安装包本身约 215 MB，压缩后变化不大。lite 版只有约 100 KB，运行时选择官方安装包。

**Q：精简后无法卸载怎么办？**
A：使用安装目录里的 `CleanerSouGouIME-uninstall.exe`，或开始菜单 → 搜狗输入法 → **卸载 (纯净版)**。它会先尝试官方卸载程序，再强制清理残留；即使官方 `Uninstall.exe` 已被删除也能卸载。如果“应用和功能”里的卸载项仍指向官方程序，运行一次新版安装器会把它改指向 `CleanerSouGouIME-uninstall.exe`。

**Q：已经装过搜狗输入法，还需要重新下载安装包吗？**
A：不需要。安装器会检测 `HKLM\Software\SogouInput` 与安装目录核心文件；检测到已安装会跳过下载/官方安装，直接进入组件选择并精简现有安装。若要修复或升级，请先卸载再运行。

**Q：安装时提示“官方安装引擎返回错误代码：-1”？**
A：`-1` 通常表示无法启动官方安装包（临时目录执行限制、杀毒软件拦截）或 `/D=` 路径解析失败。新版本已改为预写注册表安装路径，并在 `-1` 时自动从安装目录重试；仍失败时请手动运行官方安装包，或关闭拦截后换一个不含空格/括号的目录重试。

**Q：自动下载失败怎么办？**
A：到搜狗输入法官网手动下载安装包，重新运行 CleanerSouGouIME，在“选择官方安装包”页取消“自动下载”，选择本地文件即可。工具会校验 MZ 头和大小；版本不必严格是 16.11。

**Q：为什么扩展功能会被自动下载回来？**
A：`SogouComMgr.exe`/`SGTool.exe` 带有组件自动更新逻辑，会从 `dl.pinyin.sogou.com` 拉取 `.scpf` 包。新版默认勾选“阻止扩展组件自动下载”和“阻止搜狗联网下载扩展”：删除 `SogouComMgr`/`ComponentConfig`/`SuggList`、组件缓存和 `%TEMP%\*.scpf`，并给 `SGTool`、`SogouComMgr`、`SogouCloud`、`PinyinUp`、`SGDownload` 添加 Windows 防火墙出站阻止规则（不拦截保活进程；若手动勾选保留云输入/自动更新会自动放行对应程序）。若你手动取消了这两个勾选，扩展仍可能被拉回。

**Q：输入法偶尔从语言栏消失、掉线怎么办？**
A：默认保留 `SogouSvc` 服务、`SogouImeBroker.exe`、`SogouImeMgr` 计划任务、`ImeGuardCom` / `SgImeGuard` 和 `SogouPyPreloader` 这些保活链路，不要手动删除。若已被删除，重新运行安装器修复并重启；仍异常时先卸载再重装。

**Q：开机自启怎么关？**
A：开始菜单 → 搜狗输入法 → **纯净设置**，取消“开机自启”即可；重新勾选即可恢复。安装时默认保留，不作为安装组件。

**Q：原生设置在哪里打开？**
A：`SGMyInput.exe` 是原生属性设置页（`-page=confignormal`），默认保留，不删除。开始菜单 → 搜狗输入法 → **设置**，或“纯净设置”里的“打开输入法设置”。`SGTool.exe --appid=config` 是输入法管理器，不是属性设置页。

**Q：还能正常卸载吗？**
A：可以。官方安装器写入的 `Uninstall.exe` 和卸载注册表项会保留；控制面板/开始菜单卸载仍然有效。

**Q：以后还能升级吗？**
A：默认移除自动更新。要升级请先卸载，再用新版官方安装包重新运行 CleanerSouGouIME。

**Q：为什么安装时要求管理员？**
A：IME/TSF 需要注册到 `System32/SysWOW64`，服务与 `HKLM` 也需要管理员权限。这是官方安装器本身的要求。

**Q：支持 ARM64 吗？**
A：默认移除 ARM 冗余文件（`NoARM`）。如果你在 ARM64 Windows 上使用，请在“性能净化”里取消“移除 ARM 冗余文件”。

## 9. License

本仓库的脚本、NSIS 代码、文档以 **GNU Affero General Public License v3.0（AGPL-3.0-or-later）** 发布，完整文本见 [LICENSE](LICENSE)。

搜狗输入法及其相关文件、商标、安装包版权归其权利人所有，不在本仓库许可范围内；`CleanerSouGouIME` 不包含、不分发任何搜狗二进制文件。
