; Instalador para Windows, solo para el usuario actual: no pide administrador.
; Lo compila tool/empaquetar_windows.sh, que define VERSION, ORIGEN y SALIDA.
Unicode true
!include "MUI2.nsh"
!include "x64.nsh"
!include "FileFunc.nsh"

!define NOMBRE "x314 music"
!define EXE "x314_music.exe"
!define CLAVE "Software\Microsoft\Windows\CurrentVersion\Uninstall\x314_music"

Name "${NOMBRE}"
OutFile "${SALIDA}"
RequestExecutionLevel user
SetCompressor /SOLID lzma
BrandingText "${NOMBRE} ${VERSION}"

VIProductVersion "${VERSION}.0"
VIAddVersionKey "ProductName" "${NOMBRE}"
VIAddVersionKey "CompanyName" "xeland314"
VIAddVersionKey "FileDescription" "Instalador de ${NOMBRE}"
VIAddVersionKey "FileVersion" "${VERSION}"
VIAddVersionKey "ProductVersion" "${VERSION}"
VIAddVersionKey "LegalCopyright" "Copyright (C) 2026 xeland314. MIT License."

!define MUI_ICON "..\runner\resources\app_icon.ico"
!define MUI_UNICON "..\runner\resources\app_icon.ico"
!define MUI_FINISHPAGE_RUN "$INSTDIR\${EXE}"

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "Spanish"

; Con la app abierta, Windows no deja reemplazar ni borrar el programa.
!macro COMPROBAR_CERRADA
  ${If} ${FileExists} "$INSTDIR\${EXE}"
    ClearErrors
    FileOpen $0 "$INSTDIR\${EXE}" a
    ${If} ${Errors}
      MessageBox MB_OK|MB_ICONEXCLAMATION "Cierra ${NOMBRE} y vuelve a intentarlo." /SD IDOK
      SetErrorLevel 2
      Quit
    ${EndIf}
    FileClose $0
  ${EndIf}
!macroend

; Solo lo que puso el instalador, por si hubiera algo más en la carpeta.
!macro BORRAR_PROGRAMA
  Delete "$INSTDIR\${EXE}"
  Delete "$INSTDIR\*.dll"
  RMDir /r "$INSTDIR\data"
!macroend

Function .onInit
  ; Carpeta fija, aunque se pase otra con /D.
  StrCpy $INSTDIR "$LOCALAPPDATA\Programs\x314_music"
  ${IfNot} ${RunningX64}
    MessageBox MB_OK|MB_ICONSTOP "${NOMBRE} necesita Windows de 64 bits." /SD IDOK
    SetErrorLevel 2
    Quit
  ${EndIf}
  !insertmacro COMPROBAR_CERRADA
FunctionEnd

Function un.onInit
  !insertmacro COMPROBAR_CERRADA
FunctionEnd

Section
  ; Al actualizar, no deja archivos de la versión anterior.
  !insertmacro BORRAR_PROGRAMA
  SetOutPath "$INSTDIR"
  File /r "${ORIGEN}\*"
  WriteUninstaller "$INSTDIR\desinstalar.exe"
  CreateShortcut "$SMPROGRAMS\${NOMBRE}.lnk" "$INSTDIR\${EXE}"

  WriteRegStr HKCU "${CLAVE}" "DisplayName" "${NOMBRE}"
  WriteRegStr HKCU "${CLAVE}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "${CLAVE}" "Publisher" "xeland314"
  WriteRegStr HKCU "${CLAVE}" "DisplayIcon" "$INSTDIR\${EXE}"
  WriteRegStr HKCU "${CLAVE}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${CLAVE}" "UninstallString" '"$INSTDIR\desinstalar.exe"'
  WriteRegStr HKCU "${CLAVE}" "QuietUninstallString" '"$INSTDIR\desinstalar.exe" /S'
  WriteRegDWORD HKCU "${CLAVE}" "NoModify" 1
  WriteRegDWORD HKCU "${CLAVE}" "NoRepair" 1
  ${GetSize} "$INSTDIR" "/S=0K" $0 $1 $2
  WriteRegDWORD HKCU "${CLAVE}" "EstimatedSize" $0
SectionEnd

; Favoritos, letras y ajustes están en otra carpeta y se conservan.
Section "Uninstall"
  !insertmacro BORRAR_PROGRAMA
  Delete "$INSTDIR\desinstalar.exe"
  RMDir "$INSTDIR"
  Delete "$SMPROGRAMS\${NOMBRE}.lnk"
  DeleteRegKey HKCU "${CLAVE}"
SectionEnd
