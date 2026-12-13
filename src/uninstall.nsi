Unicode true
SetCompressor /SOLID zlib

!include "LogicLib.nsh"
!include "x64.nsh"

Name "CleanerSouGouIME 卸载"
Caption "CleanerSouGouIME 卸载"
BrandingText "CleanerSouGouIME 卸载 · 非官方工具"
OutFile "${OUTPUT_FILE}"
RequestExecutionLevel admin
XPStyle on
Icon "assets\app.ico"

VIProductVersion "1.0.1.0"
VIAddVersionKey /LANG=2052 "ProductName" "CleanerSouGouIME 卸载"
VIAddVersionKey /LANG=2052 "FileDescription" "搜狗输入法纯净版卸载器"
VIAddVersionKey /LANG=2052 "CompanyName" "CleanerSouGouIME contributors"
VIAddVersionKey /LANG=2052 "LegalCopyright" "AGPL-3.0-or-later"
VIAddVersionKey /LANG=2052 "FileVersion" "1.0.1"

Page instfiles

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

Section "Main"
  InitPluginsDir
  SetOutPath "$PLUGINSDIR"
  File /oname=uninstall.ps1 "uninstall.ps1"

  DetailPrint "正在卸载搜狗输入法..."
  ${If} $INSTDIR != ""
    DetailPrint "安装目录：$INSTDIR"
    nsExec::ExecToLog 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$PLUGINSDIR\uninstall.ps1" -InstallDir "$INSTDIR"'
  ${Else}
    DetailPrint "未检测到有效的安装目录，将仅清理残留注册表、服务与 IME 注册。"
    nsExec::ExecToLog 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$PLUGINSDIR\uninstall.ps1"'
  ${EndIf}
  Pop $0
  ${IfNot} ${Silent}
    ${If} $0 != 0
      MessageBox MB_ICONEXCLAMATION|MB_OK "卸载完成，但返回代码 $0。$\r$\n部分文件可能被占用或目录未通过安全校验；请查看日志并按需重启。$\r$\n$\r$\n日志：$TEMP\CleanerSouGouIME-uninstall.log"
    ${Else}
      MessageBox MB_OK|MB_ICONINFORMATION "搜狗输入法已卸载。$\r$\n$\r$\n建议重启一次以完成 IME 注册清理和锁定文件删除。"
    ${EndIf}
  ${EndIf}
SectionEnd

Function .onInit
  StrCpy $INSTDIR ""
  ReadRegStr $INSTDIR HKLM "Software\SogouInput" ""
  ${If} $INSTDIR == ""
    ${If} ${RunningX64}
      SetRegView 64
      ReadRegStr $INSTDIR HKLM "Software\SogouInput" ""
      SetRegView 32
    ${EndIf}
  ${EndIf}
  ${If} $INSTDIR == ""
    ; Only fall back to $EXEDIR if it actually looks like a Sogou/CleanerSouGouIME install dir.
    ${If} ${FileExists} "$EXEDIR\SogouExe\SogouExe.exe"
    ${OrIf} ${FileExists} "$EXEDIR\CleanerSouGouIME.json"
    ${OrIf} ${FileExists} "$EXEDIR\CleanerSouGouIME.ini"
      StrCpy $INSTDIR "$EXEDIR"
    ${EndIf}
  ${EndIf}

  ${If} $INSTDIR != ""
    Push $INSTDIR
    Call TrimTrailingBackslash
    Pop $INSTDIR
    ; Only allow a local drive-letter subdirectory (e.g. C:\Program Files (x86)\SogouInput).
    ; Reject UNC shares (\\server\share), device/volume paths (\\?\...), and drive roots (C:\).
    StrLen $0 $INSTDIR
    StrCpy $1 $INSTDIR 2 1
    ${If} $0 <= 3
    ${OrIf} $1 != ":\"
      StrCpy $INSTDIR ""
    ${EndIf}
  ${EndIf}

  ${IfNot} ${Silent}
    ${If} $INSTDIR != ""
      MessageBox MB_YESNO|MB_ICONEXCLAMATION "确定要卸载搜狗输入法吗？$\r$\n$\r$\n安装目录：$INSTDIR$\r$\n$\r$\n将先尝试官方卸载程序，然后清理残留文件、服务、注册表和 IME 注册。" IDYES +2
      Abort
    ${Else}
      MessageBox MB_YESNO|MB_ICONEXCLAMATION "未检测到搜狗输入法安装目录。$\r$\n$\r$\n是否继续清理可能残留的搜狗服务、注册表、快捷方式与 IME 注册？（不会删除当前目录中的文件）" IDYES +2
      Abort
    ${EndIf}
  ${EndIf}
FunctionEnd
