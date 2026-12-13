; CleanerSouGouIME installer
; A non-official wrapper around the official Sogou Pinyin installer.
; It never ships Sogou binaries itself: the full build embeds a user-supplied
; official installer locally; the lite build asks the user to select it.

Unicode true
SetCompressor /SOLID zlib

!include "MUI2.nsh"
!include "nsDialogs.nsh"
!include "LogicLib.nsh"
!include "FileFunc.nsh"
!include "WinVer.nsh"
!include "x64.nsh"

!define APP_NAME "CleanerSouGouIME"
!define APP_VERSION "1.0.1"
!define APP_PUBLISHER "CleanerSouGouIME contributors"
!define APP_URL "https://github.com/madlaxcb/CleanerSouGouIME"
!ifndef DIST_DIR
  !define DIST_DIR "..\dist"
!endif

Name "搜狗输入法 纯净安装器"
BrandingText "${APP_NAME} ${APP_VERSION} · 非官方精简工具"
OutFile "${OUTPUT_FILE}"
InstallDir "$PROGRAMFILES32\SogouInput"
InstallDirRegKey HKLM "Software\SogouInput" ""
!ifdef TEST_MODE
  RequestExecutionLevel user
!else
  RequestExecutionLevel admin
!endif
ShowInstDetails show
ShowUninstDetails show
XPStyle on

VIProductVersion "1.0.1.0"
VIAddVersionKey /LANG=2052 "ProductName" "CleanerSouGouIME"
VIAddVersionKey /LANG=2052 "FileDescription" "搜狗输入法纯净安装器"
VIAddVersionKey /LANG=2052 "CompanyName" "${APP_PUBLISHER}"
VIAddVersionKey /LANG=2052 "LegalCopyright" "AGPL-3.0-or-later"
VIAddVersionKey /LANG=2052 "FileVersion" "${APP_VERSION}"
VIAddVersionKey /LANG=2052 "ProductVersion" "${APP_VERSION}"

!define MUI_ICON "assets\app.ico"
!define MUI_ABORTWARNING
!define MUI_WELCOMEPAGE_TITLE "欢迎使用搜狗输入法纯净安装器"
!define MUI_WELCOMEPAGE_TEXT "本工具会先检测是否已安装搜狗输入法：$\r$\n· 已安装：跳过下载/官方安装，直接进入精简选择；$\r$\n· 未安装：调用官方安装包完成安装，再按选择精简。$\r$\n$\r$\n会移除账号、广告、推广、皮肤盒子、自动更新、搜索候选、遥测等非必要模块；核心输入、词库、补全、联想、设置与修复默认保留。$\r$\n$\r$\n本工具为非官方项目，不包含也不分发搜狗安装包。"
!define MUI_COMPONENTSPAGE_SMALLDESC
!define MUI_FINISHPAGE_TITLE "安装完成"
!define MUI_FINISHPAGE_TEXT "搜狗输入法已按你的选择完成安装/精简。$\r$\n$\r$\n建议重启一次以使输入法注册和文件清理完全生效。"

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_COMPONENTS
!define MUI_PAGE_CUSTOMFUNCTION_LEAVE DirectoryLeave
!insertmacro MUI_PAGE_DIRECTORY
!ifndef EMBED_ORIGINAL
  Page custom SelectOriginalPage SelectOriginalPageLeave
!endif
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_LANGUAGE "SimpChinese"

Var OriginalInstaller
Var ExistingInstall
Var ExistingVersion
Var ExistingPath
Var SkipOfficial
Var DetectedVersionDir
!ifndef TEST_MODE
Var VerifyResult
!endif
Var KeepNativeOpt
Var RegCheck
Var WroteUninstall64
Var DidAutoDownload
!ifndef EMBED_ORIGINAL
Var OriginalDialog
Var OriginalPathEdit
Var OriginalBrowseButton
Var OriginalStatus
Var AutoDownload
Var AutoDownloadCheck
Var DownloadUrl
Var DownloadUrlEdit
Var DownloadResult
!endif

; ---------------------------------------------------------------------------
; Helpers
; ---------------------------------------------------------------------------
Function TrimTrailingBackslash
  Exch $R0
  Push $R1
  Push $R2
  ${Do}
    StrLen $R1 $R0
    ${If} $R1 <= 0
      ${ExitDo}
    ${EndIf}
    ${If} $R1 == 3
      StrCpy $R2 $R0 2 1
      ${If} $R2 == ":\"
        ${ExitDo}
      ${EndIf}
    ${EndIf}
    StrCpy $R1 $R0 1 -1
    ${If} $R1 == "\"
      StrCpy $R0 $R0 -1
    ${Else}
      ${ExitDo}
    ${EndIf}
  ${Loop}
  Pop $R2
  Pop $R1
  Exch $R0
FunctionEnd

Function HasDoubleQuote
  Exch $R0
  Push $R1
  Push $R2
  Push $R3
  Push $R4
  StrLen $R1 $R0
  StrCpy $R2 0
  StrCpy $R4 "0"
  ${DoWhile} $R2 < $R1
    StrCpy $R3 $R0 1 $R2
    ${If} $R3 == '"'
      StrCpy $R4 "1"
      ${ExitDo}
    ${EndIf}
    IntOp $R2 $R2 + 1
  ${Loop}
  StrCpy $R0 $R4
  Pop $R4
  Pop $R3
  Pop $R2
  Pop $R1
  Exch $R0
FunctionEnd

!ifndef EMBED_ORIGINAL
Function HasUnsafeUrlChar
  Exch $R0
  Push $R1
  Push $R2
  Push $R3
  Push $R4
  StrLen $R1 $R0
  StrCpy $R2 0
  StrCpy $R4 "0"
  ${DoWhile} $R2 < $R1
    StrCpy $R3 $R0 1 $R2
    ${If} $R3 == '"'
    ${OrIf} $R3 == " "
    ${OrIf} $R3 == "$\t"
    ${OrIf} $R3 == "$\r"
    ${OrIf} $R3 == "$\n"
      StrCpy $R4 "1"
      ${ExitDo}
    ${EndIf}
    IntOp $R2 $R2 + 1
  ${Loop}
  StrCpy $R0 $R4
  Pop $R4
  Pop $R3
  Pop $R2
  Pop $R1
  Exch $R0
FunctionEnd
!endif

; Input (stack: push HintVersion first, then BaseDir)
; Output (stack): detected version subdir name (or "")
Function FindVersionDir
  Exch $R0 ; BaseDir
  Exch 1
  Exch $R1 ; HintVersion
  Push $R2
  Push $R3
  Push $R4

  StrCpy $R4 ""
  ${If} $R1 != ""
    ${If} ${FileExists} "$R0\$R1\Resource.dll"
    ${OrIf} ${FileExists} "$R0\$R1\SGTool.exe"
      StrCpy $R4 $R1
    ${EndIf}
  ${EndIf}

  ${If} $R4 == ""
    ClearErrors
    FindFirst $R2 $R3 "$R0\*"
    ${DoWhile} $R3 != ""
      ${If} $R3 != "."
      ${AndIf} $R3 != ".."
        ${If} ${FileExists} "$R0\$R3\Resource.dll"
        ${OrIf} ${FileExists} "$R0\$R3\SGTool.exe"
          StrCpy $R4 $R3
          ${ExitDo}
        ${EndIf}
      ${EndIf}
      FindNext $R2 $R3
    ${Loop}
    ${If} $R2 != ""
      FindClose $R2
    ${EndIf}
    ClearErrors
  ${EndIf}

  StrCpy $R0 $R4
  Pop $R4
  Pop $R3
  Pop $R2
  Pop $R1
  Exch $R0
FunctionEnd

; ---------------------------------------------------------------------------
; Pages
; ---------------------------------------------------------------------------
Function .onInit
  InitPluginsDir
  StrCpy $OriginalInstaller ""
  StrCpy $DidAutoDownload 0

  ; Prefer an official installer placed next to this EXE (lite build).
  ${If} ${FileExists} "$EXEDIR\sogou_pinyin_guanwang16.11.exe"
    StrCpy $OriginalInstaller "$EXEDIR\sogou_pinyin_guanwang16.11.exe"
  ${EndIf}
  !ifdef TEST_MODE
    StrCpy $OriginalInstaller "${TEST_SETUP}"
  !endif
  !ifndef EMBED_ORIGINAL
    StrCpy $AutoDownload 0
    StrCpy $DownloadUrl "https://ime-sec.gtimg.com/202612121718/905026619088b769767b9b5a2215b946/pc/sogou_pinyin_guanwang16.11.exe"
    ${If} $OriginalInstaller == ""
      StrCpy $AutoDownload 1
    ${EndIf}
  !endif

  ; Detect an existing Sogou installation. If the core is present we skip the
  ; official installer/download entirely and go straight to component cleanup.
  StrCpy $ExistingInstall 0
  StrCpy $ExistingVersion ""
  StrCpy $ExistingPath ""
  StrCpy $SkipOfficial 0
  StrCpy $DetectedVersionDir ""

  ReadRegStr $ExistingVersion HKLM "Software\SogouInput" "Version"
  ReadRegStr $ExistingPath HKLM "Software\SogouInput" ""
  ${If} $ExistingVersion == ""
    ${If} ${RunningX64}
      ; 64-bit view (in case Sogou was installed by a 64-bit installer).
      SetRegView 64
      ReadRegStr $ExistingVersion HKLM "Software\SogouInput" "Version"
      ReadRegStr $ExistingPath HKLM "Software\SogouInput" ""
      SetRegView 32
    ${EndIf}
  ${EndIf}

  ${If} $ExistingPath != ""
    Push $ExistingPath
    Call TrimTrailingBackslash
    Pop $ExistingPath
    Push $ExistingVersion
    Push $ExistingPath
    Call FindVersionDir
    Pop $DetectedVersionDir
  ${EndIf}

  ; Do not require SGMyInput.exe here because users may have previously opted
  ; into removing the native settings UI.
  ${If} $ExistingVersion != ""
  ${AndIf} $ExistingPath != ""
  ${AndIf} $DetectedVersionDir != ""
  ${AndIf} ${FileExists} "$ExistingPath\$DetectedVersionDir\Resource.dll"
  ${AndIf} ${FileExists} "$ExistingPath\SogouExe\SogouExe.exe"
    StrCpy $ExistingInstall 1
    StrCpy $SkipOfficial 1
    StrCpy $INSTDIR $ExistingPath
    !ifndef EMBED_ORIGINAL
      StrCpy $AutoDownload 0
    !endif
    ${IfNot} ${Silent}
      MessageBox MB_OK|MB_ICONINFORMATION "检测到已安装搜狗输入法（版本 $ExistingVersion）。$\r$\n安装目录：$ExistingPath$\r$\n$\r$\n将跳过官方安装/下载，直接进入精简选择。"
    ${EndIf}
  ${ElseIf} $ExistingVersion != ""
    ${IfNot} ${Silent}
      MessageBox MB_ICONEXCLAMATION "检测到搜狗输入法注册表（版本 $ExistingVersion），但安装目录不完整：$\r$\n$ExistingPath$\r$\n$\r$\n将按新安装处理，尝试修复/覆盖安装。"
    ${EndIf}
  ${EndIf}

  !ifdef TEST_MODE
    ; Test mode must never touch a real Sogou installation.
    StrCpy $ExistingInstall 0
    StrCpy $SkipOfficial 0
    StrCpy $ExistingPath ""
  !endif
FunctionEnd

Function DirectoryLeave
  ; Existing install: always clean the detected directory, even if the user
  ; edited the path box.
  ${If} $ExistingInstall == 1
    StrCpy $INSTDIR $ExistingPath
  ${EndIf}
  Push $INSTDIR
  Call TrimTrailingBackslash
  Pop $INSTDIR
  StrLen $0 $INSTDIR
  ${If} $0 == 3
    StrCpy $1 $INSTDIR 2 1
    ${If} $1 == ":\"
      MessageBox MB_ICONSTOP "不能直接安装到磁盘根目录，请选择子目录（例如 C:\Program Files (x86)\SogouInput）。"
      Abort
    ${EndIf}
  ${EndIf}
  Push $INSTDIR
  Call HasDoubleQuote
  Pop $0
  ${If} $0 == "1"
    MessageBox MB_ICONSTOP "安装目录路径不能包含双引号，请重新选择。"
    Abort
  ${EndIf}
FunctionEnd

!ifndef EMBED_ORIGINAL
Function SelectOriginalPage
  ${If} $ExistingInstall == 1
    Abort
  ${EndIf}
  !insertmacro MUI_HEADER_TEXT "选择官方安装包" "请选择官方下载的 sogou_pinyin_guanwang16.11.exe（约 215 MB）"

  nsDialogs::Create 1018
  Pop $OriginalDialog
  ${If} $OriginalDialog == error
    Abort
  ${EndIf}

  ${NSD_CreateLabel} 0 0 100% 32u "本工具不附带搜狗安装包。请先到搜狗输入法官网下载 16.11 安装包，然后在此选择。$\r$\n文件仅用于本机安装，不会被上传。"
  Pop $0

  ${NSD_CreateText} 0 40u 82% 13u "$OriginalInstaller"
  Pop $OriginalPathEdit

  ${NSD_CreateButton} 84% 40u 16% 13u "浏览..."
  Pop $OriginalBrowseButton
  ${NSD_OnClick} $OriginalBrowseButton OnBrowseOriginal

  ${NSD_CreateLabel} 0 62u 100% 24u ""
  Pop $OriginalStatus

  ${NSD_CreateCheckbox} 0 92u 100% 12u "自动下载官方安装包（推荐，约 215 MB）"
  Pop $AutoDownloadCheck
  ${If} $AutoDownload == 1
    ${NSD_SetState} $AutoDownloadCheck ${BST_CHECKED}
  ${EndIf}

  ${NSD_CreateLabel} 0 110u 12% 12u "下载地址："
  Pop $0
  ${NSD_CreateText} 12% 109u 88% 13u "$DownloadUrl"
  Pop $DownloadUrlEdit

  ${NSD_CreateLabel} 0 128u 100% 18u "如果自动下载失败，可手动下载官方安装包，取消勾选后选择本地文件；版本不必严格是 16.11。"
  Pop $0

  Call UpdateOriginalStatus
  nsDialogs::Show
FunctionEnd

Function OnBrowseOriginal
  nsDialogs::SelectFileDialog open "选择官方搜狗输入法安装包" "搜狗输入法安装包 (*.exe)|*.exe||"
  Pop $0
  ${If} $0 != ""
    ${NSD_SetText} $OriginalPathEdit "$0"
    StrCpy $OriginalInstaller "$0"
    ${NSD_SetState} $AutoDownloadCheck ${BST_UNCHECKED}
    Call UpdateOriginalStatus
  ${EndIf}
FunctionEnd

Function UpdateOriginalStatus
  ${If} $OriginalInstaller == ""
    ${NSD_SetText} $OriginalStatus "尚未选择安装包；可以直接使用上方“自动下载”，或选择本地文件。"
  ${Else}
    ${If} ${FileExists} "$OriginalInstaller"
      ${GetSize} "$OriginalInstaller" "/S=0K" $0 $1 $2
      ${GetFileVersion} "$OriginalInstaller" $3
      ${If} $0 > 50000
        ${If} $3 == ""
          ${NSD_SetText} $OriginalStatus "已选择（未读取到版本）：$OriginalInstaller（$0 KB）"
        ${Else}
          ${NSD_SetText} $OriginalStatus "已选择：$OriginalInstaller（版本 $3，$0 KB）"
        ${EndIf}
      ${Else}
        ${NSD_SetText} $OriginalStatus "文件偏小（$0 KB），可能不是完整安装包。"
      ${EndIf}
    ${Else}
      ${NSD_SetText} $OriginalStatus "文件不存在：$OriginalInstaller"
    ${EndIf}
  ${EndIf}
FunctionEnd

Function SelectOriginalPageLeave
  ${NSD_GetState} $AutoDownloadCheck $0
  ${If} $0 == ${BST_CHECKED}
    ${NSD_GetText} $DownloadUrlEdit $DownloadUrl
    ${If} $DownloadUrl == ""
      MessageBox MB_ICONSTOP "下载地址为空。请填写官方安装包地址，或取消勾选后选择本地文件。"
      Abort
    ${EndIf}
    StrCpy $1 $DownloadUrl 8
    ${If} $1 != "https://"
      MessageBox MB_ICONSTOP "下载地址必须以 https:// 开头。请填写官方 HTTPS 地址，或取消勾选后选择本地文件。"
      Abort
    ${EndIf}
    Push $DownloadUrl
    Call HasUnsafeUrlChar
    Pop $1
    ${If} $1 == "1"
      MessageBox MB_ICONSTOP "下载地址包含非法字符（引号或空白）。请检查地址，或取消勾选后选择本地文件。"
      Abort
    ${EndIf}
    ; Clear any previously selected local file so SecInstall actually downloads.
    StrCpy $OriginalInstaller ""
    StrCpy $AutoDownload 1
    Return
  ${EndIf}

  StrCpy $AutoDownload 0
  ${NSD_GetText} $OriginalPathEdit $OriginalInstaller
  ${If} $OriginalInstaller == ""
    MessageBox MB_ICONSTOP "请选择本地安装包，或勾选“自动下载官方安装包”。"
    Abort
  ${EndIf}
  Push $OriginalInstaller
  Call HasDoubleQuote
  Pop $1
  ${If} $1 == "1"
    MessageBox MB_ICONSTOP "安装包路径不能包含双引号，请重新选择。"
    Abort
  ${EndIf}
  ${IfNot} ${FileExists} "$OriginalInstaller"
    MessageBox MB_ICONSTOP "安装包不存在：$\r$\n$OriginalInstaller"
    Abort
  ${EndIf}
  ${GetSize} "$OriginalInstaller" "/S=0K" $0 $1 $2
  ${If} $0 < 50000
    MessageBox MB_ICONSTOP "所选文件只有 $0 KB，不是完整的搜狗安装包。"
    Abort
  ${EndIf}

  ; 基础 PE 校验：安装包必须是 Windows 可执行文件。
  FileOpen $4 "$OriginalInstaller" r
  FileRead $4 $5 2
  FileClose $4
  StrCmp $5 "MZ" +3
    MessageBox MB_ICONSTOP "所选文件不是有效的 Windows 安装包（缺少 MZ 头）。"
    Abort

  ; 版本不严格限制；只提示，方便用户选择其他 16.x 安装包。
  ${GetFileVersion} "$OriginalInstaller" $3
  StrCmp $3 "" +2
    DetailPrint "本地安装包版本：$3"
FunctionEnd
!endif

; ---------------------------------------------------------------------------
; Sections: core / practical
; ---------------------------------------------------------------------------
Section "核心输入法（必选）" SecCore
  SectionIn RO
  WriteINIStr "$PLUGINSDIR\options.ini" "options" "Core" "1"
SectionEnd

Section "词库 / 补全 / 联想（推荐，必选）" SecSmart
  SectionIn RO
  WriteINIStr "$PLUGINSDIR\options.ini" "options" "KeepSmart" "1"
SectionEnd

Section "设置 / 修复 / 默认输入法引导（必选）" SecTools
  SectionIn RO
  WriteINIStr "$PLUGINSDIR\options.ini" "options" "KeepTools" "1"
SectionEnd

; ---------------------------------------------------------------------------
; Sections: native UI (default KEEP)
; ---------------------------------------------------------------------------
SectionGroup "原生 UI（默认保留）" SecGroupNativeUI

  Section /o "删除原生设置/个人中心 UI（改用纯净设置）" SecNoNativeSettings
    WriteINIStr "$PLUGINSDIR\options.ini" "options" "KeepNativeSettings" "0"
  SectionEnd

SectionGroupEnd

; ---------------------------------------------------------------------------
; Sections: optional components (default OFF)
; ---------------------------------------------------------------------------
SectionGroup "可选组件（默认不安装）" SecGroupComponents

  Section /o "手写输入" SecHandInput
    WriteINIStr "$PLUGINSDIR\options.ini" "options" "KeepHandInput" "1"
  SectionEnd

  Section /o "图片表情" SecPicFace
    WriteINIStr "$PLUGINSDIR\options.ini" "options" "KeepPicFace" "1"
  SectionEnd

  Section /o "Flash 皮肤引擎（旧版，不建议）" SecSogouFlash
    WriteINIStr "$PLUGINSDIR\options.ini" "options" "KeepSogouFlash" "1"
  SectionEnd

  Section /o "智能工具 / 汪仔 / 文件搜索（IChat）" SecIChat
    WriteINIStr "$PLUGINSDIR\options.ini" "options" "KeepIChat" "1"
  SectionEnd

  Section /o "PDF / 商业中心" SecBizCenter
    WriteINIStr "$PLUGINSDIR\options.ini" "options" "KeepBizCenter" "1"
  SectionEnd

  Section /o "游戏中心" SecGameCenter
    WriteINIStr "$PLUGINSDIR\options.ini" "options" "KeepGameCenter" "1"
  SectionEnd

  Section /o "桌面宠物" SecPet
    WriteINIStr "$PLUGINSDIR\options.ini" "options" "KeepPet" "1"
  SectionEnd

  Section /o "系统美化" SecBeautify
    WriteINIStr "$PLUGINSDIR\options.ini" "options" "KeepBeautify" "1"
  SectionEnd

SectionGroupEnd

; ---------------------------------------------------------------------------
; Sections: optional features (default OFF)
; ---------------------------------------------------------------------------
SectionGroup "可选功能（默认不安装）" SecGroupFeatures

  Section /o "颜文字" SecKaomoji
    WriteINIStr "$PLUGINSDIR\options.ini" "options" "KeepKaomoji" "1"
  SectionEnd

  Section /o "屏幕截图" SecScreenshot
    WriteINIStr "$PLUGINSDIR\options.ini" "options" "KeepScreenshot" "1"
  SectionEnd

  Section /o "语音 / OCR / 工具箱" SecSmartAssistant
    WriteINIStr "$PLUGINSDIR\options.ini" "options" "KeepSmartAssistant" "1"
  SectionEnd

SectionGroupEnd

; ---------------------------------------------------------------------------
; Sections: network / updates / telemetry (default OFF = removed)
; ---------------------------------------------------------------------------
SectionGroup "网络、更新与推广（默认全部移除）" SecGroupNetwork

  Section /o "云输入 / 云候选" SecCloud
    WriteINIStr "$PLUGINSDIR\options.ini" "options" "KeepCloud" "1"
  SectionEnd

  Section /o "账户同步 / 个人中心" SecAccount
    WriteINIStr "$PLUGINSDIR\options.ini" "options" "KeepAccount" "1"
  SectionEnd

  Section /o "搜索候选" SecSearch
    WriteINIStr "$PLUGINSDIR\options.ini" "options" "KeepSearch" "1"
  SectionEnd

  Section /o "自动更新 / P2P 加速" SecUpdate
    WriteINIStr "$PLUGINSDIR\options.ini" "options" "KeepUpdate" "1"
  SectionEnd

  Section /o "遥测 / 崩溃反馈" SecTelemetry
    WriteINIStr "$PLUGINSDIR\options.ini" "options" "KeepTelemetry" "1"
  SectionEnd

  Section /o "广告 / 推广 / 皮肤推荐" SecPromo
    WriteINIStr "$PLUGINSDIR\options.ini" "options" "KeepPromo" "1"
  SectionEnd

SectionGroupEnd

; ---------------------------------------------------------------------------
; Sections: performance cleanup (default ON)
; ---------------------------------------------------------------------------
SectionGroup "性能净化（默认开启）" SecGroupClean

  Section "清理系统集成 / 防火墙例外 / IE 策略 / 推广快捷方式" SecCleanSystem
    WriteINIStr "$PLUGINSDIR\options.ini" "options" "CleanSystem" "1"
  SectionEnd

  Section "移除 ARM 冗余文件" SecNoARM
    WriteINIStr "$PLUGINSDIR\options.ini" "options" "NoARM" "1"
  SectionEnd

  Section "阻止扩展组件自动下载（推荐）" SecNoComponentAutoUpdate
    WriteINIStr "$PLUGINSDIR\options.ini" "options" "NoComponentAutoUpdate" "1"
  SectionEnd

  Section "阻止搜狗联网下载扩展（推荐）" SecBlockSogouNetwork
    WriteINIStr "$PLUGINSDIR\options.ini" "options" "BlockSogouNetwork" "1"
  SectionEnd

SectionGroupEnd

; ---------------------------------------------------------------------------
; Hidden install section
; ---------------------------------------------------------------------------
Section "-Install" SecInstall
  InitPluginsDir
  SetOutPath "$PLUGINSDIR"

  ; Normalize $INSTDIR even in silent (/S /D=...) invocations so trailing
  ; backslashes cannot break PowerShell command-line argument parsing.
  Push $INSTDIR
  Call TrimTrailingBackslash
  Pop $INSTDIR
  StrLen $0 $INSTDIR
  ${If} $0 == 3
    StrCpy $1 $INSTDIR 2 1
    ${If} $1 == ":\"
      ${IfNot} ${Silent}
        MessageBox MB_ICONSTOP|MB_OK "安装目录不能是磁盘根目录，已中止安装。"
      ${EndIf}
      Abort
    ${EndIf}
  ${EndIf}
  Push $INSTDIR
  Call HasDoubleQuote
  Pop $0
  ${If} $0 == "1"
    ${IfNot} ${Silent}
      MessageBox MB_ICONSTOP|MB_OK "安装目录路径包含非法引号，已中止安装。"
    ${EndIf}
    Abort
  ${EndIf}

  ; Payload: cleaner + config + settings tool
  File /oname=cleaner.ps1 "cleaner.ps1"
  File /oname=download.ps1 "download.ps1"
  File /oname=modules.json "config\modules.json"
  File /oname=components.json "config\components.json"
  File /oname=CleanerSouGouIMESettings.exe "${DIST_DIR}\CleanerSouGouIMESettings.exe"
  File /oname=CleanerSouGouIME-uninstall.exe "${DIST_DIR}\CleanerSouGouIME-uninstall.exe"
  File /oname=LICENSE "..\LICENSE"
  File /oname=NOTICE "..\NOTICE"

  ; Official installer: embedded in full build, user-selected in lite build.
  !ifdef TEST_MODE
    File /oname=sogou_setup.exe "${TEST_SETUP}"
    StrCpy $OriginalInstaller "$PLUGINSDIR\sogou_setup.exe"
    WriteINIStr "$PLUGINSDIR\options.ini" "options" "CleanSystem" "0"
  !else
    !ifdef EMBED_ORIGINAL
      ; Keep the official filename: the Sogou installer derives region/type
      ; information from its own executable name.
      File /oname=sogou_pinyin_guanwang16.11.exe "${ORIGINAL_INSTALLER}"
      StrCpy $OriginalInstaller "$PLUGINSDIR\sogou_pinyin_guanwang16.11.exe"
    !endif
  !endif

  !ifndef EMBED_ORIGINAL
    ${If} $SkipOfficial == 1
      DetailPrint "检测到已安装搜狗输入法，跳过官方安装包下载。"
    ${Else}
      ${If} $AutoDownload == 1
        ${If} $OriginalInstaller == ""
          DetailPrint "正在自动下载并校验官方安装包..."
          DetailPrint "下载地址：$DownloadUrl"
          nsExec::ExecToLog 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$PLUGINSDIR\download.ps1" -Url "$DownloadUrl" -OutFile "$PLUGINSDIR\sogou_pinyin_guanwang16.11.exe"'
          Pop $DownloadResult
          ${If} $DownloadResult != 0
            ${IfNot} ${Silent}
              MessageBox MB_ICONSTOP|MB_OK "自动下载或数字签名校验失败。$\r$\n$\r$\n请手动从搜狗官网下载官方安装包，重新运行本工具，在“选择官方安装包”页取消自动下载并选择本地文件。"
            ${EndIf}
            Abort
          ${EndIf}
          StrCpy $OriginalInstaller "$PLUGINSDIR\sogou_pinyin_guanwang16.11.exe"
          StrCpy $DidAutoDownload 1
        ${EndIf}
      ${EndIf}
    ${EndIf}
  !endif

  ${If} $SkipOfficial == 1
    DetailPrint "检测到已安装搜狗输入法，跳过官方安装，直接精简现有文件。"
    CreateDirectory "$INSTDIR"
    FileOpen $9 "$INSTDIR\CleanerSouGouIME-install.log" w
    FileWrite $9 "Existing Sogou installation detected.$\r$\n"
    FileWrite $9 "Official installer skipped. InstallDir: $INSTDIR$\r$\n"
    FileClose $9
  ${Else}
    DetailPrint "正在校验并调用官方安装引擎（静默安装）..."
    DetailPrint "目标目录：$INSTDIR"
    ; Pre-seed the install path instead of passing /D= on the command line:
    ; Sogou's installer is a custom NSIS build and paths containing spaces /
    ; parentheses (the default Program Files path) can make /D= parsing fail.
    ${IfNot} ${FileExists} "$OriginalInstaller"
      ${IfNot} ${Silent}
        MessageBox MB_ICONSTOP|MB_OK "安装包不存在：$\r$\n$OriginalInstaller"
      ${EndIf}
      Abort
    ${EndIf}

    !ifndef TEST_MODE
      ${If} $DidAutoDownload != 1
        DetailPrint "正在校验官方安装包 Authenticode 数字签名..."
        nsExec::ExecToLog 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$PLUGINSDIR\download.ps1" -VerifyOnly -MinSizeMB 50 -OutFile "$OriginalInstaller"'
        Pop $VerifyResult
        ${If} $VerifyResult != 0
          ${IfNot} ${Silent}
            MessageBox MB_ICONSTOP|MB_OK "安装包未通过搜狗/腾讯官方数字签名或完整性校验，已中止安装。$\r$\n$\r$\n请从搜狗输入法官网重新下载正版安装包后再试。"
          ${EndIf}
          Abort
        ${EndIf}
      ${EndIf}
    !endif

    ${GetSize} "$OriginalInstaller" "/S=0K" $2 $3 $4
    DetailPrint "安装包大小：$2 KB"

    CreateDirectory "$INSTDIR"
    FileOpen $9 "$INSTDIR\CleanerSouGouIME-install.log" w
    FileWrite $9 "CleanerSouGouIME installer$\r$\n"
    FileWrite $9 "Official installer: $OriginalInstaller$\r$\n"
    FileWrite $9 "Size: $2 KB$\r$\n"

    !ifdef TEST_MODE
      ExecWait '"$OriginalInstaller" /S /D=$INSTDIR' $0
    !else
      WriteRegStr HKLM "Software\SogouInput" "" "$INSTDIR"
      ExecWait '"$OriginalInstaller" /S' $0
    !endif

    ${If} $0 == -1
      DetailPrint "首次启动返回 -1，尝试从安装目录重试（规避临时目录执行限制）..."
      FileWrite $9 "First attempt returned -1; retrying from install dir.$\r$\n"
      CreateDirectory "$INSTDIR"
      ${If} $OriginalInstaller != "$INSTDIR\sogou_pinyin_guanwang16.11.exe"
        CopyFiles /SILENT "$OriginalInstaller" "$INSTDIR\sogou_pinyin_guanwang16.11.exe"
        StrCpy $OriginalInstaller "$INSTDIR\sogou_pinyin_guanwang16.11.exe"
      ${EndIf}
      ExecWait '"$OriginalInstaller" /S' $0
    ${EndIf}

    FileWrite $9 "Exit code: $0$\r$\n"
    FileClose $9

    ${If} $0 != 0
      ; The Sogou installer sometimes returns a non-zero code after it has
      ; already copied the core files (for example when the same version is
      ; already installed). Treat that as success if the core exists.
      Push ""
      Push $INSTDIR
      Call FindVersionDir
      Pop $DetectedVersionDir
      ${If} $DetectedVersionDir != ""
      ${AndIf} ${FileExists} "$INSTDIR\$DetectedVersionDir\Resource.dll"
        ${IfNot} ${Silent}
          MessageBox MB_OK|MB_ICONEXCLAMATION "官方安装器返回代码 $0，但核心文件已经存在（版本 $DetectedVersionDir）。$\r$\n将继续执行组件精简；如果输入法无法使用，请重启或先卸载后重装。$\r$\n$\r$\n日志：$INSTDIR\CleanerSouGouIME-install.log"
        ${EndIf}
      ${Else}
        ${IfNot} ${Silent}
          MessageBox MB_ICONSTOP|MB_OK "官方安装引擎返回错误代码：$0$\r$\n$\r$\n可能原因：$\r$\n1. 安装包不完整或被杀毒软件拦截；$\r$\n2. 当前用户没有管理员权限；$\r$\n3. 目标目录不可写。$\r$\n$\r$\n可尝试：关闭拦截、换一个安装目录，或手动运行官方安装包。$\r$\n$\r$\n详细日志：$INSTDIR\CleanerSouGouIME-install.log"
        ${EndIf}
        Abort
      ${EndIf}
    ${EndIf}

    ; Remove the fallback copy from the install root if we created it.
    ${If} $OriginalInstaller == "$INSTDIR\sogou_pinyin_guanwang16.11.exe"
      Delete "$INSTDIR\sogou_pinyin_guanwang16.11.exe"
    ${EndIf}
  ${EndIf}

  Sleep 2500

  ; Place tools before cleanup so the cleaner can point the Settings shortcut
  ; at the clean settings panel when native settings are removed.
  CopyFiles /SILENT "$PLUGINSDIR\CleanerSouGouIMESettings.exe" "$INSTDIR\CleanerSouGouIMESettings.exe"
  CopyFiles /SILENT "$PLUGINSDIR\CleanerSouGouIME-uninstall.exe" "$INSTDIR\CleanerSouGouIME-uninstall.exe"
  CopyFiles /SILENT "$PLUGINSDIR\LICENSE" "$INSTDIR\LICENSE"
  CopyFiles /SILENT "$PLUGINSDIR\NOTICE" "$INSTDIR\NOTICE"

  DetailPrint "正在按选择精简组件与推广模块..."
  nsExec::ExecToLog 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$PLUGINSDIR\cleaner.ps1" -InstallDir "$INSTDIR" -OptionsFile "$PLUGINSDIR\options.ini" -ModulesFile "$PLUGINSDIR\modules.json" -ComponentsFile "$PLUGINSDIR\components.json"'
  Pop $1
  ${If} $1 != 0
    ${IfNot} ${Silent}
      MessageBox MB_ICONEXCLAMATION|MB_OK "精简步骤返回代码 $1。$\r$\n安装已完成，但部分清理可能未生效。$\r$\n请查看：$INSTDIR\CleanerSouGouIME.log"
    ${EndIf}
  ${EndIf}

  ; Only warn about missing SGMyInput.exe when the user chose to keep native UI.
  ClearErrors
  ReadINIStr $KeepNativeOpt "$PLUGINSDIR\options.ini" "options" "KeepNativeSettings"
  ClearErrors
  ${If} $KeepNativeOpt != "0"
    Push ""
    Push $INSTDIR
    Call FindVersionDir
    Pop $DetectedVersionDir
    ${If} $DetectedVersionDir == ""
    ${OrIfNot} ${FileExists} "$INSTDIR\$DetectedVersionDir\SGMyInput.exe"
      ${IfNot} ${Silent}
        MessageBox MB_ICONEXCLAMATION|MB_OK "警告：原生设置组件 SGMyInput.exe 缺失，输入法设置将无法打开。$\r$\n$\r$\n请先卸载搜狗输入法，再重新运行本安装器；或手动运行官方安装包修复。"
      ${EndIf}
    ${EndIf}
  ${EndIf}

  ; Start menu shortcuts
  SetShellVarContext current
  CreateDirectory "$SMPROGRAMS\搜狗输入法"
  CreateShortCut "$SMPROGRAMS\搜狗输入法\纯净设置.lnk" "$INSTDIR\CleanerSouGouIMESettings.exe" "" "$INSTDIR\CleanerSouGouIMESettings.exe" 0
  CreateShortCut "$SMPROGRAMS\搜狗输入法\卸载 (纯净版).lnk" "$INSTDIR\CleanerSouGouIME-uninstall.exe" "" "$INSTDIR\CleanerSouGouIME-uninstall.exe" 0

  ; Point existing Apps & Features entries at our uninstaller without creating
  ; orphan partial keys in an unused registry view.
  StrCpy $WroteUninstall64 0
  ${If} ${RunningX64}
    SetRegView 64
    ReadRegStr $RegCheck HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\Sogou Input" "DisplayName"
    ${If} $RegCheck == ""
      ReadRegStr $RegCheck HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\Sogou Input" "UninstallString"
    ${EndIf}
    ${If} $RegCheck != ""
      WriteRegStr HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\Sogou Input" "UninstallString" '"$INSTDIR\CleanerSouGouIME-uninstall.exe"'
      WriteRegStr HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\Sogou Input" "QuietUninstallString" '"$INSTDIR\CleanerSouGouIME-uninstall.exe" /S'
      StrCpy $WroteUninstall64 1
    ${EndIf}
    SetRegView 32
  ${EndIf}
  ReadRegStr $RegCheck HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\Sogou Input" "DisplayName"
  ${If} $RegCheck == ""
    ReadRegStr $RegCheck HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\Sogou Input" "UninstallString"
  ${EndIf}
  ${If} $RegCheck != ""
  ${OrIf} $WroteUninstall64 == 0
    WriteRegStr HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\Sogou Input" "UninstallString" '"$INSTDIR\CleanerSouGouIME-uninstall.exe"'
    WriteRegStr HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\Sogou Input" "QuietUninstallString" '"$INSTDIR\CleanerSouGouIME-uninstall.exe" /S'
  ${EndIf}

  ; Marker + copy of selected options
  CopyFiles /SILENT "$PLUGINSDIR\options.ini" "$INSTDIR\CleanerSouGouIME-options.ini"
  WriteINIStr "$INSTDIR\CleanerSouGouIME.ini" "info" "Version" "${APP_VERSION}"
  WriteINIStr "$INSTDIR\CleanerSouGouIME.ini" "info" "Options" "CleanerSouGouIME-options.ini"

  DetailPrint "完成。"
SectionEnd

; ---------------------------------------------------------------------------
; Descriptions
; ---------------------------------------------------------------------------
!insertmacro MUI_FUNCTION_DESCRIPTION_BEGIN
  !insertmacro MUI_DESCRIPTION_TEXT ${SecCore} "IME/TSF 核心、资源、皮肤渲染、词库、补全与基础配置。必选。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SecSmart} "系统词库、语言模型、补全、联想、智能人名、英文/网址补全等实用功能。必选。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SecTools} "SGTool 设置/托盘、SGWizard 默认输入法设置向导、输入法修复器、IME 安装/注册工具、签名与压缩库。必选，保证设置与默认输入法引导可用。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SecHandInput} "鼠标/触控手写输入组件（HandInput）。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SecPicFace} "QQ/微信候选中的图片表情与表情包（PicFace）。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SecSogouFlash} "旧版 Flash 皮肤引擎（SogouFlash）。Flash 已停止支持，不建议安装。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SecIChat} "IChat/汪仔/文件搜索组件，包含腾讯电脑管家文件搜索库。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SecBizCenter} "PDF 阅读/转换、资源管理器右键菜单、通知与 5 个 MSIX 扩展（biz_center/biz_pdf）。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SecGameCenter} "游戏中心入口（game_center）。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SecPet} "桌面宠物（isgpet）。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SecBeautify} "系统美化组件（systembeautify）。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SecKaomoji} "颜文字面板（SGKaomoji）。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SecScreenshot} "屏幕截图工具（screencapture）。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SecSmartAssistant} "语音输入、OCR、工具箱窗口（SGSmartAssistant、SGSpeechManage、SogouToolkits）。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SecCloud} "云计算代理、云候选、云词库（SogouCloud、networkbase、SGCurlHelper）。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SecAccount} "账户同步调度与登录（userNetSchedule）。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SecSearch} "候选中显示联网搜索推荐（SearchCand）。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SecUpdate} "自动升级、P2P 更新、Shiply 热更新（PinyinUp、SGDownload、shiply、sogou_torrent）。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SecTelemetry} "灯塔埋点、天象设备指纹、日志、崩溃反馈、Bugly（beacon、qimei、Sogoulog、crashrpt、bugly）。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SecPromo} "商业推广、皮肤推荐、应用盒子、推广图标（SGBizLauncher、SGWebRender、AppBox、pandorabox）。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SecCleanSystem} "移除 9 条防火墙例外、5 条 IE 提升策略、推广快捷方式与错误上报；保留 SogouSvc、SogouImeBroker、ImeGuardCom、SogouPyPreloader 等输入法保活项。开机自启可在“纯净设置”中开关。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SecNoARM} "删除 ARM64 专用 DLL/EXE（Resource_ARM、SearchCand_ARM、Install_ARM 等），x64 机器可安全移除。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SecNoComponentAutoUpdate} "删除 SogouComMgr/ComponentConfig/SuggList 及 ProgramData 组件缓存，阻止 IChat、PDF、游戏中心等扩展被自动下载回来。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SecNoNativeSettings} "删除 SGMyInput.exe 原生设置/个人中心 UI，开始菜单“设置”改为纯净设置。默认不勾选，保留原生设置页。"
  !insertmacro MUI_DESCRIPTION_TEXT ${SecBlockSogouNetwork} "为 SGTool、SogouComMgr、SogouCloud、PinyinUp、SGDownload 添加 Windows 防火墙出站阻止规则，防止扩展、皮肤、广告被重新下载；不拦截 SogouSvc/SogouImeBroker/SogouExe 等保活进程。"
!insertmacro MUI_FUNCTION_DESCRIPTION_END
