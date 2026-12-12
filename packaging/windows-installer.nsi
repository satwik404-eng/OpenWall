Unicode True
!include "MUI2.nsh"
!include "LogicLib.nsh"
!include "FileFunc.nsh"
!ifndef VERSION
!define VERSION "2.0.0"
!endif
!ifndef PAYLOAD
!error "Pass /DPAYLOAD=<publish folder>"
!endif
!ifndef OUTFILE
!define OUTFILE "OpenWall-Windows-x64-Setup.exe"
!endif
Name "OpenWall"
OutFile "${OUTFILE}"
InstallDir "$LOCALAPPDATA\Programs\OpenWall"
RequestExecutionLevel user
SetCompressor /SOLID lzma
VIProductVersion "${VERSION}.0"
VIAddVersionKey "ProductName" "OpenWall"
VIAddVersionKey "FileDescription" "OpenWall Installer"
VIAddVersionKey "FileVersion" "${VERSION}"
VIAddVersionKey "LegalCopyright" "OpenWall contributors. MIT License."
!define MUI_ABORTWARNING
!define MUI_FINISHPAGE_RUN "$INSTDIR\OpenWall.exe"
!define MUI_FINISHPAGE_RUN_TEXT "Open OpenWall"
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"
Var KeepBackup

Function .onInit
  SetShellVarContext current
  ${GetParameters} $R0
  ClearErrors
  ${GetOptions} $R0 "/KEEPBACKUP=" $KeepBackup
  ClearErrors
  ; Respect the app's own single-instance mutex. Never kill another program.
  System::Call 'kernel32::OpenMutexW(i 0x100000, i 0, w "OpenWall.Desktop.1") p .r0'
  ${If} $0 != 0
    System::Call 'kernel32::CloseHandle(p r0)'
    IfSilent blocked
    MessageBox MB_OK|MB_ICONINFORMATION "Please quit OpenWall from its tray menu before installing the update."
    blocked:
    SetErrorLevel 10
    Abort
  ${EndIf}
FunctionEnd

Section "OpenWall"
  IfFileExists "$INSTDIR.previous\*" 0 no_previous
    SetErrorLevel 11
    Abort "A previous update still needs to finish. Reopen OpenWall before trying again."
  no_previous:
  IfFileExists "$INSTDIR\*" 0 install_files
    IfFileExists "$INSTDIR\openwall-install.json" managed_folder
      SetErrorLevel 12
      Abort "The destination contains files from an unmanaged installation. Move that folder aside first. Your video library is separate."
    managed_folder:
    ClearErrors
    Rename "$INSTDIR" "$INSTDIR.previous"
    ${If} ${Errors}
      SetErrorLevel 13
      Abort "Could not replace the previous app. Close OpenWall and try again."
    ${EndIf}
  install_files:
  ClearErrors
  SetOutPath "$INSTDIR"
  File /r "${PAYLOAD}\*.*"
  ${If} ${Errors}
    SetOutPath "$TEMP"
    RMDir /r "$INSTDIR"
    Rename "$INSTDIR.previous" "$INSTDIR"
    SetErrorLevel 14
    Abort "The update could not be installed. The previous app has been restored."
  ${EndIf}
  FileOpen $0 "$INSTDIR\openwall-install.json" w
  FileWrite $0 '{$\"id$\":$\"org.openwall.desktop$\",$\"version$\":$\"${VERSION}$\"}'
  FileClose $0
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  CreateDirectory "$SMPROGRAMS\OpenWall"
  CreateShortcut "$SMPROGRAMS\OpenWall\OpenWall.lnk" "$INSTDIR\OpenWall.exe"
  ; Keep the shortcut name stable so Windows retains its Startup apps setting on upgrade.
  CreateDirectory "$SMSTARTUP"
  CreateShortcut "$SMSTARTUP\OpenWall.lnk" "$INSTDIR\OpenWall.exe"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\OpenWall" "DisplayName" "OpenWall"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\OpenWall" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\OpenWall" "Publisher" "OpenWall contributors"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\OpenWall" "UninstallString" '$\"$INSTDIR\Uninstall.exe$\"'
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\OpenWall" "NoModify" 1
  WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\OpenWall" "NoRepair" 1
  ${If} $KeepBackup != "1"
    SetOutPath "$TEMP"
    RMDir /r "$INSTDIR.previous"
  ${EndIf}
SectionEnd

Section "Uninstall"
  ; Keep the durable library, imported videos and original source files.
  SetShellVarContext current
  Delete "$SMSTARTUP\OpenWall.lnk"
  Delete "$SMPROGRAMS\OpenWall\OpenWall.lnk"
  RMDir "$SMPROGRAMS\OpenWall"
  DeleteRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\OpenWall"
  SetOutPath "$TEMP"
  RMDir /r "$INSTDIR"
SectionEnd
