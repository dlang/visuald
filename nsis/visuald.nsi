;VisualD installation script

; define EXPRESS to add Express Versions to the selection of installable VS versions
; !define EXPRESS

; define CV2PDB to include cv2pdb installation (expected at ../../../cv2pdb/trunk)
!define CV2PDB

; define MAGO to include mago installation (expected at ../../../mago)
!define MAGO

; define DPARSER to include DParser COM server installation (expected at ../bin/Release/DParserCOMServer)
!define DPARSER

; define VDSERVER to include vdserver COM server installation
; !define VDSERVER

; define DMDSERVER to include dmdserver COM server installation
!define DMDSERVER

; define VDEXTENSIONS to include C# extensions (expected at ../bin/Release/vdextensions)
!define VDEXTENSIONS

; define MSBUILD to include msbuild extensions for vcxproj (expected at ../msbuild)
!define MSBUILD

; define DUB to include dub project templates
; !define DUB

; define DMD source path to include dmd installation
; !define DMD 
!define DMD_VERSION "2.114.0"
!define DMD_SRC c:\d\dmd-${DMD_VERSION}
!define DMD_ZIP dmd.${DMD_VERSION}.windows.7z

; define LDC to include ldc installation
; !define LDC
!define LDC_VERSION "1.43.0"
!define LDC_BASE ldc2-${LDC_VERSION}-windows-multilib
!define LDC_SRC c:\d\${LDC_BASE}
!define LDC_ZIP ${LDC_BASE}.7z

!define DOWNLOADS c:\d\Downloads

; define VS2019 to include VS2019 support
; !define VS2019

; define VS2022 to include VS2022 support
; !define VS2022

; define VS2026 to include VS2026 support
; !define VS2026

!ifdef DMD
  !define DMD_PAGE_INI "basedir.ini"
!else
  !define DMD_PAGE_INI "dmdinstall.ini"
!endif

;--------------------------------
;Include Modern UI

  !include "MUI2.nsh"
  !include "Memento.nsh"
  !include "Sections.nsh"
  !include "StrFunc.nsh"
  !include "TextFunc.nsh"
  !include "InstallOptions.nsh"
  !include "x64.nsh"

  !include "uninstall_helper.nsh"
  !include "replaceinfile.nsh"

  ${StrTrimNewLines}

;--------------------------------
;General
  !searchparse /file ../version "#define VERSION_MAJOR " VERSION_MAJOR
  !searchparse /file ../version "#define VERSION_MINOR " VERSION_MINOR
  !searchparse /file ../version "#define VERSION_REVISION " VERSION_REVISION
  !searchparse /file ../version "#define VERSION_BETA " VERSION_BETA
  !searchparse /file ../version "#define VERSION_BUILD " VERSION_BUILD

  !searchreplace VERSION_MAJOR ${VERSION_MAJOR} " " ""
  !searchreplace VERSION_MINOR ${VERSION_MINOR} " " ""
  !searchreplace VERSION_REVISION ${VERSION_REVISION} " " ""
  !searchreplace VERSION_BETA  "${VERSION_BETA}"   " " ""
  !searchreplace VERSION_BUILD "${VERSION_BUILD}" " " ""
  
  !if "${VERSION_BUILD}" == "0"
    !define VERSION "${VERSION_MAJOR}.${VERSION_MINOR}.${VERSION_REVISION}"
  !else
    !define VERSION "${VERSION_MAJOR}.${VERSION_MINOR}.${VERSION_REVISION}${VERSION_BETA}${VERSION_BUILD}"
  !endif
  
;  !define MUI_ICON "Extensions\vdlogo.ico"
  !define MUI_HEADERIMAGE
  !define MUI_HEADERIMAGE_BITMAP "Extensions\vdlogo.bmp"
  !define MUI_HEADERIMAGE_RIGHT
  !define MUI_HEADERIMAGE_BITMAP_STRETCH AspectFitHeight
  !define MUI_COMPONENTSPAGE_SMALLDESC

  !define AUTHOR "Rainer Schuetze"
  !define APPNAME "VisualD"
  !define LONG_APPNAME "Visual D"
  !define VERYLONG_APPNAME "Visual D - Visual Studio Integration of the D Programming Language"

  !define DLLNAME "visuald.dll"
!ifndef CONFIG
  !define CONFIG  "Release"
!endif
!ifndef CONFIG_X64
  !define CONFIG_X64  "Release COFF32"
!endif
!ifndef CONFIG_ARM64
  !define CONFIG_ARM64  "Release COFF32"
!endif
!ifndef CONFIG_DMDSERVER
  !define CONFIG_DMDSERVER  "Release"
!endif

  ;Name and file
  Name "${LONG_APPNAME}"
  Caption "${LONG_APPNAME} ${VERSION} Setup"
!ifdef DMD
  !ifdef LDC
    !define OUT_SUFFIX "-dmd-${DMD_VERSION}-ldc2-${LDC_VERSION}"
  !else
    !define OUT_SUFFIX "-dmd-${DMD_VERSION}"
  !endif
!else
  !define OUT_SUFFIX ""
!endif
  OutFile "..\..\downloads\${APPNAME}-v${VERSION}${OUT_SUFFIX}.exe"

  SetDatablockOptimize off
!ifdef DMD
  SetCompressor /solid lzma
  SetCompressorDictSize 112
!else
  SetCompressor /solid lzma
  SetCompressorDictSize 112
!endif

  !define UNINSTALL_REGISTRY_ROOT HKLM
  !define UNINSTALL_REGISTRY_KEY  Software\Microsoft\Windows\CurrentVersion\Uninstall\${APPNAME}

  !define MEMENTO_REGISTRY_ROOT   ${UNINSTALL_REGISTRY_ROOT}
  !define MEMENTO_REGISTRY_KEY    ${UNINSTALL_REGISTRY_KEY}
  
  !define VS_REGISTRY_ROOT        HKLM
!ifdef VS_NET
  !define VS_NET_REGISTRY_KEY     SOFTWARE\Microsoft\VisualStudio\7.1
!endif
  !define VS2005_REGISTRY_KEY     SOFTWARE\Microsoft\VisualStudio\8.0
  !define VS2008_REGISTRY_KEY     SOFTWARE\Microsoft\VisualStudio\9.0
  !define VS2010_REGISTRY_KEY     SOFTWARE\Microsoft\VisualStudio\10.0
  !define VS2012_REGISTRY_KEY     SOFTWARE\Microsoft\VisualStudio\11.0
  !define VS2013_REGISTRY_KEY     SOFTWARE\Microsoft\VisualStudio\12.0
  !define VS2015_REGISTRY_KEY     SOFTWARE\Microsoft\VisualStudio\14.0
  !define VS2017_REGISTRY_KEY     SOFTWARE\Microsoft\VisualStudio\15.0
  !define VS2019_REGISTRY_KEY     SOFTWARE\Microsoft\VisualStudio\16.0
  !define VS2022_REGISTRY_KEY     SOFTWARE\Microsoft\VisualStudio\17.0
  !define VS2026_REGISTRY_KEY     SOFTWARE\Microsoft\VisualStudio\18.0
  !define VS2017_INSTALL_KEY      SOFTWARE\Microsoft\VisualStudio\SxS\VS7
!ifdef EXPRESS
  !define VCEXP2008_REGISTRY_KEY  SOFTWARE\Microsoft\VCExpress\9.0
  !define VCEXP2010_REGISTRY_KEY  SOFTWARE\Microsoft\VCExpress\10.0
!endif
  !define VDSETTINGS_KEY          "\ToolsOptionsPages\Projects\Visual D Settings"
  
  !define EXTENSION_DIR_ROOT      "\Extensions\${AUTHOR}"
  !define EXTENSION_DIR_APP       "${EXTENSION_DIR_ROOT}\${APPNAME}"
  !define EXTENSION_DIR           "${EXTENSION_DIR_APP}\${VERSION_MAJOR}.${VERSION_MINOR}"

  ; The MefComponent assets in extension.vsixmanifest are paths relative to the
  ; extension folder, so the MEF assemblies are copied into that folder.
  ; The copies in $INSTDIR are still needed for the COM registration performed by
  ; visuald.dll, which writes a CodeBase pointing at them (see visuald\register.d).
!ifdef VDEXTENSIONS
  !macro CopyMefExtensions
    ${File} ..\bin\Release\vdextensions\obj\ vdextensions.dll
  !macroend
  !macro CopyMefExtensions15
    ${File} ..\bin\Release\vdextensions\obj\ vdextensions.dll
    ${File} ..\bin\Release\vdext15\obj\ vdext15.dll
  !macroend
  ; vdext17.dll implements the search platform ("Go to all") of Visual Studio 2022
  ; and later. It references assemblies that do not exist in Visual Studio 2017 and
  ; 2019, so those versions keep using the Extensions_vs15 manifest without it.
  !macro CopyMefExtensions17
    ${File} ..\bin\Release\vdextensions\obj\ vdextensions.dll
    ${File} ..\bin\Release\vdext15\obj\ vdext15.dll
    ${File} ..\bin\Release\vdext17\obj\ vdext17.dll
  !macroend
!else
  !macro CopyMefExtensions
  !macroend
  !macro CopyMefExtensions15
  !macroend
  !macro CopyMefExtensions17
  !macroend
!endif
  !define CopyMefExtensions   "!insertmacro CopyMefExtensions"
  !define CopyMefExtensions15 "!insertmacro CopyMefExtensions15"
  !define CopyMefExtensions17 "!insertmacro CopyMefExtensions17"

  !define WIN32_EXCEPTION_KEY     AD7Metrics\Exception\{3B476D35-A401-11D2-AAD4-00C04F990171}
  
!ifdef MAGO
  !define MAGO_CLSID              {97348AC0-2B6B-4B99-A245-4C7E2C09D403}
  !define MAGO_ENGINE_KEY         AD7Metrics\Engine\${MAGO_CLSID}
  !define MAGO_EXCEPTION_KEY      AD7Metrics\Exception\${MAGO_CLSID}
  !define MAGO_ABOUT              "A debug engine dedicated to debugging applications written in the D programming language. See the project website at http://www.dsource.org/projects/mago_debugger for more information. Copyright (c) 2010-2014 Aldo J. Nunez"
  !define MAGO_SOURCE             ..\..\..\mago

  !searchparse /file ${MAGO_SOURCE}/include/magoversion.h "#define MAGO_VERSION_MAJOR " MAGO_VERSION_MAJOR
  !searchparse /file ${MAGO_SOURCE}/include/magoversion.h "#define MAGO_VERSION_MINOR " MAGO_VERSION_MINOR
  !searchparse /file ${MAGO_SOURCE}/include/magoversion.h "#define MAGO_VERSION_BUILD " MAGO_VERSION_BUILD

  !searchreplace MAGO_VERSION_MAJOR ${MAGO_VERSION_MAJOR} " " ""
  !searchreplace MAGO_VERSION_MINOR ${MAGO_VERSION_MINOR} " " ""
  !searchreplace MAGO_VERSION_BUILD ${MAGO_VERSION_BUILD} " " ""

  !define MAGO_VERSION "${MAGO_VERSION_MAJOR}.${MAGO_VERSION_MINOR}.${MAGO_VERSION_BUILD}"
  !echo "MAGO_VERSION = ${MAGO_VERSION}"

  !define LANGUAGE_CLSID              {002a2de9-8bb6-484d-9800-7e4ad4084715}
  !define VENDOR_CLSID                {002a2de9-8bb6-484d-987e-7e4ad4084715}
  !define MAGO_EE_KEY                 AD7Metrics\ExpressionEvaluator\${LANGUAGE_CLSID}\${VENDOR_CLSID}
!endif

  !define VS2019Filename "vs_community2019.exe"
  !define VS2022Filename "vs_community2022.exe"

  !define VS2019Url "https://download.visualstudio.microsoft.com/download/pr/8ab6eab3-e151-4f4d-9ca5-07f8434e46bb/8cc1a4ebd138b5d0c2b97501a198f5eacdc434daa8a5c6564c8e23fdaaad3619/vs_Community.exe"
  !define VS2022Url "https://c2rsetup.officeapps.live.com/c2r/downloadVS.aspx?sku=community&channel=Release&version=VS2022"

  !define VSINSTALLER "$PROGRAMFILES\Microsoft Visual Studio\Installer\vs_installer.exe"

  ;Default installation folder
  InstallDir "$PROGRAMFILES\${APPNAME}"

  ;Get installation folder from registry if available
  InstallDirRegKey HKLM "Software\${APPNAME}" ""
  InstallDirRegKey HKCU "Software\${APPNAME}" "$INSTDIR"

  ;Request admin privileges for Windows Vista
  RequestExecutionLevel admin

  ReserveFile ${DMD_PAGE_INI}
  ReserveFile /Plugin INetC.dll
  ReserveFile "vsinstall.ini"
  ReserveFile "vcinstall.ini"
!ifdef DMD ; doesn't work in NSIS3 on appveyor
;  ReserveFile "${NSISDIR}\Plugins\InstallOptions.dll"
!endif

;--------------------------------
; register win32 macro
!macro RegisterWin32Exception Root Exception
  WriteRegDWORD ${VS_REGISTRY_ROOT} "${Root}\${WIN32_EXCEPTION_KEY}\${Exception}" "Code" 0xE0440001
  WriteRegDWORD ${VS_REGISTRY_ROOT} "${Root}\${WIN32_EXCEPTION_KEY}\${Exception}" "State" 3
!macroend
!define RegisterWin32Exception "!insertmacro RegisterWin32Exception"

; register macro
!macro RegisterException Root Exception
  WriteRegDWORD ${VS_REGISTRY_ROOT} "${Root}\${MAGO_EXCEPTION_KEY}\${Exception}" "Code" 0
  WriteRegDWORD ${VS_REGISTRY_ROOT} "${Root}\${MAGO_EXCEPTION_KEY}\${Exception}" "State" 3
!macroend
!define RegisterException "!insertmacro RegisterException"

;--------------------------------
;installation time variables
  Var DMDInstallDir
  Var DInstallDir
  Var CompilerInstallDir
  Var VSVersion
  Var VCVersion
  Var VCPath

;--------------------------------
;Interface Settings

  !define MUI_ABORTWARNING

;--------------------------------
;Pages

  !define MUI_TEXT_WELCOME_INFO_TITLE "Welcome to the ${LONG_APPNAME} ${VERSION} Setup Wizard"
  !insertmacro MUI_PAGE_WELCOME
  !insertmacro MUI_PAGE_LICENSE "license"

  Page custom VSInstallPage ValidateVSInstallPage
  Page custom VCInstallPage ValidateVCInstallPage

  !insertmacro MUI_PAGE_COMPONENTS
  !insertmacro MUI_PAGE_DIRECTORY

  Page custom DMDInstallPage ValidateDMDInstallPage
  
  !insertmacro MUI_PAGE_INSTFILES
  !insertmacro MUI_PAGE_FINISH

  !insertmacro MUI_UNPAGE_WELCOME
  !insertmacro MUI_UNPAGE_CONFIRM
  !insertmacro MUI_UNPAGE_INSTFILES
  !insertmacro MUI_UNPAGE_FINISH

;--------------------------------
;Languages

  !insertmacro MUI_LANGUAGE "English"

;--------------------------------
;Installer Section

Section -openlogfile
 CreateDirectory "$INSTDIR"
 IfFileExists "$INSTDIR\${UninstLog}" +3
  FileOpen $UninstLog "$INSTDIR\${UninstLog}" w
 Goto +4
  SetFileAttributes "$INSTDIR\${UninstLog}" NORMAL
  FileOpen $UninstLog "$INSTDIR\${UninstLog}" a
  FileSeek $UninstLog 0 END
SectionEnd

Section "Visual Studio package" SecPackage

  SectionIn RO
  ${SetOutPath} "$INSTDIR"
  
  ${File} "..\bin\${CONFIG}\" ${DLLNAME}
  ${File} "..\bin\${CONFIG}\vdserver\" vdserver.tlb
  ${File} "..\bin\${CONFIG}\" pipedmd.exe
  ${File} "..\bin\${CONFIG}\" mb2utf16.exe
  ;; ${File} "..\bin\${CONFIG}\" filemonitor.dll
  ${File} "..\bin\Release\" dcxxfilt.exe
  ${File} ..\ README.md
  ${File} ..\ LICENSE.txt
  ${File} ..\ CHANGES

!ifdef VDSERVER
  ${File} "..\bin\${CONFIG}\" vdserver.exe
!endif

!ifdef VDEXTENSIONS
  ${File} ..\bin\Release\vdextensions\obj\ vdextensions.dll
  ${File} ..\bin\Release\vdext15\obj\ vdext15.dll
!endif

!ifdef DMDSERVER
  ${File} "..\bin\${CONFIG_DMDSERVER}\x64\" dmdserver.exe
  ${SetOutPath} "$INSTDIR\dmdserver"
  ${File} "..\..\binaries\" dmdserver-2.110.exe
  ${File} "..\..\binaries\" dmdserver-2.111.exe
  ${File} "..\..\binaries\" dmdserver-2.112.exe
  ${File} "..\..\binaries\" dmdserver-2.113.exe
!endif

!ifdef DPARSER
  ${SetOutPath} "$INSTDIR\DParser"
  ${File} ..\bin\Release\DParserCOMServer\ DParserCOMServer.exe
  ${File} ..\bin\Release\DParserCOMServer\ D_Parser.dll
!endif

!ifdef VS2022
  ${SetOutPath} "$INSTDIR\x64"
  ${File} "..\bin\${CONFIG_X64}\x64\" ${DLLNAME}
  ${SetOutPath} "$INSTDIR\arm64"
  ${File} "..\bin\${CONFIG_ARM64}\ARM64\" ${DLLNAME}
!endif

  ${SetOutPath} "$INSTDIR"
  ; restart templates from scratch to not keep old files
  RmDir /r "$INSTDIR\Templates"
!ifdef DUB
  File /r ..\visuald\Templates
!else
  File /r /x DUB /x DUBTemplates.vsdir ..\visuald\Templates
!endif

  Call RegisterIVDServer
!ifdef VDSERVER
  Call RegisterVDServer
!endif

!ifdef DMDSERVER
  Call RegisterDMDServer
!endif

!ifdef DPARSER
  Call RegisterDParser
!endif

!ifdef MSBUILD
  ${SetOutPath} "$INSTDIR\msbuild"
  ${File} ..\msbuild\ dcompile.targets
  ${File} ..\msbuild\ dcompile.props
  ${File} ..\msbuild\ dcompile_defaults.props
  ${File} ..\msbuild\ dub.props
  ${File} ..\msbuild\ dub.targets
  ${File} ..\msbuild\ dmd.xml
  ${File} ..\msbuild\ ldc.xml
  ${File} ..\msbuild\ general_d.snippet
  ${File} ..\msbuild\ d2.ico
  ${File} ..\msbuild\ di.ico
  ${File} "..\bin\${CONFIG}\" pipelink.exe
  ${File} ..\bin\dbuild\release\obj\ dbuild.12.0.dll
  ${File} ..\bin\dbuild\release-v14\obj\ dbuild.14.0.dll
  ${File} ..\bin\dbuild\release-v15\obj\ dbuild.15.0.dll
!ifdef VS2019
  ${File} ..\bin\dbuild\release-v16\obj\ dbuild.16.0.dll
  ${File} ..\bin\dbuild\release-v16_1\obj\ dbuild.16.1.dll
!endif
!ifdef VS2022
  ${File} ..\bin\dbuild\release-v17_0\obj\ dbuild.17.0.dll
  ${File} ..\bin\dbuild\release-v17_1\obj\ dbuild.17.1.dll
  ${File} ..\bin\dbuild\release-v17_2\obj\ dbuild.17.2.dll
  ${File} ..\bin\dbuild\release-v17_3\obj\ dbuild.17.3.dll
  ${File} ..\bin\dbuild\release-v17_4\obj\ dbuild.17.4.dll
  ${File} ..\bin\dbuild\release-v17_5\obj\ dbuild.17.5.dll
  ${File} ..\bin\dbuild\release-v17_6\obj\ dbuild.17.6.dll
  ${File} ..\bin\dbuild\release-v17_7\obj\ dbuild.17.7.dll
  ${File} ..\bin\dbuild\release-v17_8\obj\ dbuild.17.8.dll
  ${File} ..\bin\dbuild\release-v17_9\obj\ dbuild.17.9.dll
  ${File} ..\bin\dbuild\release-v17_10\obj\ dbuild.17.10.dll
  ${File} ..\bin\dbuild\release-v17_11\obj\ dbuild.17.11.dll
  ${File} ..\bin\dbuild\release-v17_12\obj\ dbuild.17.12.dll
  ${File} ..\bin\dbuild\release-v17_13\obj\ dbuild.17.13.dll
  ${File} ..\bin\dbuild\release-v17_14\obj\ dbuild.17.14.dll
!endif
!ifdef VS2026
  ${File} ..\bin\dbuild\release-v18_0\obj\ dbuild.18.0.dll
  ${File} ..\bin\dbuild\release-v18_0\obj\ dbuild.18.1.dll
  ${File} ..\bin\dbuild\release-v18_0\obj\ dbuild.18.2.dll
  ${File} ..\bin\dbuild\release-v18_0\obj\ dbuild.18.3.dll
  ${File} ..\bin\dbuild\release-v18_0\obj\ dbuild.18.4.dll
  ${File} ..\bin\dbuild\release-v18_0\obj\ dbuild.18.5.dll
  ${File} ..\bin\dbuild\release-v18_0\obj\ dbuild.18.6.dll
  ${File} ..\bin\dbuild\release-v18_0\obj\ dbuild.18.7.dll
  ${File} ..\bin\dbuild\release-v18_0\obj\ dbuild.18.8.dll
  ${File} ..\bin\dbuild\release-v18_0\obj\ dbuild.18.9.dll
  ${File} ..\bin\dbuild\release-v18_0\obj\ dbuild.18.10.dll
  ${File} ..\bin\dbuild\release-v18_0\obj\ dbuild.18.11.dll
  ${File} ..\bin\dbuild\release-v18_0\obj\ dbuild.18.12.dll
  ${File} ..\bin\dbuild\release-v18_0\obj\ dbuild.18.13.dll
  ${File} ..\bin\dbuild\release-v18_0\obj\ dbuild.18.14.dll
  ${File} ..\bin\dbuild\release-v18_0\obj\ dbuild.18.15.dll
  ${File} ..\bin\dbuild\release-v18_0\obj\ dbuild.18.16.dll
  ${File} ..\bin\dbuild\release-v18_0\obj\ dbuild.18.17.dll
  ${File} ..\bin\dbuild\release-v18_0\obj\ dbuild.18.18.dll
  ${File} ..\bin\dbuild\release-v18_0\obj\ dbuild.18.19.dll
  ${File} ..\bin\dbuild\release-v18_0\obj\ dbuild.18.20.dll
  ${File} ..\bin\dbuild\release-v18_0\obj\ dbuild.18.21.dll
  ${File} ..\bin\dbuild\release-v18_0\obj\ dbuild.18.22.dll
  ${File} ..\bin\dbuild\release-v18_0\obj\ dbuild.18.23.dll
  ${File} ..\bin\dbuild\release-v18_0\obj\ dbuild.18.24.dll
  ${File} ..\bin\dbuild\release-v18_0\obj\ dbuild.18.25.dll
!endif
  WriteRegStr HKLM "Software\${APPNAME}" "msbuild" $INSTDIR\msbuild
!endif

  ${SetOutPath} "$INSTDIR\7z"
  ${File} ..\tools\7z\ 7za.exe
  ${File} ..\tools\7z\ License.txt

  ;Store installation folder
  WriteRegStr HKLM "Software\${APPNAME}" "" $INSTDIR

  ;Create uninstaller
  WriteRegStr ${UNINSTALL_REGISTRY_ROOT} "${UNINSTALL_REGISTRY_KEY}" "DisplayName" "${VERYLONG_APPNAME}"
  WriteRegStr ${UNINSTALL_REGISTRY_ROOT} "${UNINSTALL_REGISTRY_KEY}" "DisplayIcon" "$INSTDIR\${DLLNAME}"
  WriteRegStr ${UNINSTALL_REGISTRY_ROOT} "${UNINSTALL_REGISTRY_KEY}" "DisplayVersion" "${VERSION}"
  WriteRegStr ${UNINSTALL_REGISTRY_ROOT} "${UNINSTALL_REGISTRY_KEY}" "Publisher" "${AUTHOR}"
  WriteRegStr ${UNINSTALL_REGISTRY_ROOT} "${UNINSTALL_REGISTRY_KEY}" "Comments" "${VERYLONG_APPNAME}"
  WriteRegStr ${UNINSTALL_REGISTRY_ROOT} "${UNINSTALL_REGISTRY_KEY}" "UninstallString" "$INSTDIR\uninstall.exe"
  
  WriteUninstaller "$INSTDIR\Uninstall.exe"
 
SectionEnd

!ifdef DMD
;--------------------------------
${MementoSection} "Install DMD" SecDMD

  ; not using ${File} to keep compiler even if Visual D uninstalled

  !define DmdBaseDir "$CompilerInstallDir\dmd-${DMD_VERSION}"
!ifdef DMD_ZIP
  ; the 7z contains the dmd2 sub directory
  ${SetOutPath} "$CompilerInstallDir\Downloads"
  File ${DOWNLOADS}\${DMD_ZIP}
  ${SetOutPath} "${DmdBaseDir}.tmp"
  nsExec::ExecToLog '"$INSTDIR\7z\7za.exe" x "$CompilerInstallDir\Downloads\${DMD_ZIP}" -y -o"${DmdBaseDir}.tmp"'
  Pop $0

  ${If} $0 != 0
      MessageBox MB_ICONSTOP 'Failed to extract DMD.$\r$\n"$INSTDIR\7z\7za.exe" x "$CompilerInstallDir\Downloads ${DMD_ZIP}" -y -o"${DmdBaseDir}.tmp"$\r$\nError code: $0'
      Abort
  ${EndIf}
  ${SetOutPath} "$CompilerInstallDir"
  Rename "${DmdBaseDir}.tmp\dmd2" "${DmdBaseDir}"
  RMDir "${DmdBaseDir}.tmp"
!else
  ${SetOutPath} "${DmdBaseDir}"
  File /r ${DMD_SRC}\html
  ;File /r ${DMD_SRC}\samples
  File /r ${DMD_SRC}\src
  File /r ${DMD_SRC}\windows
  File ${DMD_SRC}\license.txt
  File ${DMD_SRC}\readme.txt
!endif

  WriteRegStr HKLM "Software\${APPNAME}" "DMDInstallDir" ${DmdBaseDir}

${MementoSectionEnd}
!endif

!ifdef LDC
;--------------------------------
${MementoSection} "Install LDC" SecLDC

  ; not using ${File} to keep compiler even if Visual D uninstalled

  !define LdcBaseDir "$CompilerInstallDir\${LDC_BASE}"
!ifdef LDC_ZIP
  ; the 7z contains the ${LDC_BASE} sub directory
  ${SetOutPath} "$CompilerInstallDir\Downloads"
  File ${DOWNLOADS}\${LDC_ZIP}
  ${SetOutPath} "${LdcBaseDir}"
  nsExec::ExecToLog '"$INSTDIR\7z\7za.exe" x "$CompilerInstallDir\Downloads\${LDC_ZIP}" -y -o"$CompilerInstallDir"'
  Pop $0

  ${If} $0 != 0
    MessageBox MB_ICONSTOP 'Failed to extract LDC.$\r$\n"$INSTDIR\7z\7za.exe" x "$CompilerInstallDir\Downloads\${LDC_ZIP}" -y -o"$CompilerInstallDir"$\r$\nError code: $0'
    Abort
  ${EndIf}
!else
  ${SetOutPath} "${LdcBaseDir}"
  File /r ${LDC_SRC}\bin
  File /r ${LDC_SRC}\etc
  File /r ${LDC_SRC}\import
  File /r ${LDC_SRC}\lib32
  File /r ${LDC_SRC}\lib64
  File ${LDC_SRC}\*.*
!endif
  WriteRegStr HKLM "Software\${APPNAME}" "LDCInstallDir" "${LdcBaseDir}"

${MementoSectionEnd}
!endif

!ifdef VS_NET
;--------------------------------
${MementoSection} "Install in VS.NET" SecVS_NET

  ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" RunDLLRegister ${VS_NET_REGISTRY_KEY}'
  ;WriteRegStr ${VS_REGISTRY_ROOT} "${VS_NET_REGISTRY_KEY}${VDSETTINGS_KEY}" "DMDInstallDir" $DMDInstallDir
  ${RegisterWin32Exception} ${VS_NET_REGISTRY_KEY} "Win32 Exceptions\D Exception"
  
${MementoSectionEnd}
!endif

;--------------------------------
${MementoSection} "Install in VS 2005" SecVS2005

  ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" RunDLLRegister ${VS2005_REGISTRY_KEY}'
  ;WriteRegStr ${VS_REGISTRY_ROOT} "${VS2005_REGISTRY_KEY}${VDSETTINGS_KEY}" "DMDInstallDir" $DMDInstallDir
  ${RegisterWin32Exception} ${VS2005_REGISTRY_KEY} "Win32 Exceptions\D Exception"
  
${MementoSectionEnd}

;--------------------------------
${MementoSection} "Install in VS 2008" SecVS2008

  ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" RunDLLRegister ${VS2008_REGISTRY_KEY}'
  ;WriteRegStr ${VS_REGISTRY_ROOT} "${VS2008_REGISTRY_KEY}${VDSETTINGS_KEY}" "DMDInstallDir" $DMDInstallDir 
  ${RegisterWin32Exception} ${VS2008_REGISTRY_KEY} "Win32 Exceptions\D Exception"

${MementoSectionEnd}

;--------------------------------
${MementoSection} "Install in VS 2010" SecVS2010

  ;ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" RunDLLRegister ${VS2010_REGISTRY_KEY}'
  ;WriteRegStr ${VS_REGISTRY_ROOT} "${VS2010_REGISTRY_KEY}${VDSETTINGS_KEY}" "DMDInstallDir" $DMDInstallDir
  ${RegisterWin32Exception} ${VS2010_REGISTRY_KEY} "Win32 Exceptions\D Exception"

  ReadRegStr $1 ${VS_REGISTRY_ROOT} "${VS2010_REGISTRY_KEY}" InstallDir
  RMDir /r '$1${EXTENSION_DIR_APP}'
  ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" WritePackageDef ${VS2010_REGISTRY_KEY} $1${EXTENSION_DIR}\visuald.pkgdef'
  ${AddItem} "$1${EXTENSION_DIR}\visuald.pkgdef"

  ${SetOutPath} "$1${EXTENSION_DIR}"
  ${File} ..\nsis\Extensions\ extension.vsixmanifest
  ${File} ..\nsis\Extensions\ vdlogo.ico
  ${CopyMefExtensions}
  ${AddItem} "$1${EXTENSION_DIR}"
  
  GetFullPathName /SHORT $0 $INSTDIR
  !insertmacro ReplaceInFile "$1${EXTENSION_DIR}\extension.vsixmanifest" "VDINSTALLPATH" "$0" NoBackup
  !insertmacro ReplaceInFile "$1${EXTENSION_DIR}\extension.vsixmanifest" "VSVERSION" "10" NoBackup
  !insertmacro ReplaceInFile "$1${EXTENSION_DIR}\extension.vsixmanifest" "VDVERSION" "${VERSION_MAJOR}.${VERSION_MINOR}" NoBackup

  ${SetOutPath} "$1\PublicAssemblies"
  ${File} "..\bin\Release\VisualDWizard\obj\" VisualDWizard.dll

${MementoSectionEnd}

;--------------------------------
${MementoSection} "Install in VS 2012" SecVS2012

  ;ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" RunDLLRegister ${VS2012_REGISTRY_KEY}'
  ;WriteRegStr ${VS_REGISTRY_ROOT} "${VS2012_REGISTRY_KEY}${VDSETTINGS_KEY}" "DMDInstallDir" $DMDInstallDir
  ${RegisterWin32Exception} ${VS2012_REGISTRY_KEY} "Win32 Exceptions\D Exception"

  ReadRegStr $1 ${VS_REGISTRY_ROOT} "${VS2012_REGISTRY_KEY}" InstallDir
  RMDir /r '$1${EXTENSION_DIR_APP}'
  ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" WritePackageDef ${VS2012_REGISTRY_KEY} $1${EXTENSION_DIR}\visuald.pkgdef'
  ${AddItem} "$1${EXTENSION_DIR}\visuald.pkgdef"

  ${SetOutPath} "$1${EXTENSION_DIR}"
  ${File} ..\nsis\Extensions\ extension.vsixmanifest
  ${File} ..\nsis\Extensions\ vdlogo.ico
  ${CopyMefExtensions}
  ${AddItem} "$1${EXTENSION_DIR}"
  
  GetFullPathName /SHORT $0 $INSTDIR
  !insertmacro ReplaceInFile "$1${EXTENSION_DIR}\extension.vsixmanifest" "VDINSTALLPATH" "$0" NoBackup
  !insertmacro ReplaceInFile "$1${EXTENSION_DIR}\extension.vsixmanifest" "VSVERSION" "11" NoBackup
  !insertmacro ReplaceInFile "$1${EXTENSION_DIR}\extension.vsixmanifest" "VDVERSION" "${VERSION_MAJOR}.${VERSION_MINOR}" NoBackup

  !ifdef MAGO
    ${SetOutPath} "$1\..\Packages\Debugger"
    ${File} ${MAGO_SOURCE}\bin\Win32\Release\ MagoNatCC.dll
    ${File} ${MAGO_SOURCE}\bin\Win32\Release\ MagoNatCC.vsdconfig
  !endif

  ${SetOutPath} "$1\PublicAssemblies"
  ${File} "..\bin\Release\VisualDWizard\obj\" VisualDWizard.dll

${MementoSectionEnd}

;--------------------------------
${MementoSection} "Install in VS 2013" SecVS2013

  ;ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" RunDLLRegister ${VS2013_REGISTRY_KEY}'
  ;WriteRegStr ${VS_REGISTRY_ROOT} "${VS2013_REGISTRY_KEY}${VDSETTINGS_KEY}" "DMDInstallDir" $DMDInstallDir
  ${RegisterWin32Exception} ${VS2013_REGISTRY_KEY} "Win32 Exceptions\D Exception"

  ReadRegStr $1 ${VS_REGISTRY_ROOT} "${VS2013_REGISTRY_KEY}" InstallDir
  RMDir /r '$1${EXTENSION_DIR_APP}'
  ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" WritePackageDef ${VS2013_REGISTRY_KEY} $1${EXTENSION_DIR}\visuald.pkgdef'
  ${AddItem} "$1${EXTENSION_DIR}\visuald.pkgdef"

  ${SetOutPath} "$1${EXTENSION_DIR}"
  ${File} ..\nsis\Extensions_vs12\ extension.vsixmanifest
  ${File} ..\nsis\Extensions\ vdlogo.ico
  ${CopyMefExtensions}
  ${AddItem} "$1${EXTENSION_DIR}"

  GetFullPathName /SHORT $0 $INSTDIR
  !insertmacro ReplaceInFile "$1${EXTENSION_DIR}\extension.vsixmanifest" "VDINSTALLPATH" "$0" NoBackup
  !insertmacro ReplaceInFile "$1${EXTENSION_DIR}\extension.vsixmanifest" "VSVERSION" "12" NoBackup
  !insertmacro ReplaceInFile "$1${EXTENSION_DIR}\extension.vsixmanifest" "VDVERSION" "${VERSION_MAJOR}.${VERSION_MINOR}" NoBackup

  !ifdef MAGO
    ${SetOutPath} "$1\..\Packages\Debugger"
    ${File} ${MAGO_SOURCE}\bin\Win32\Release\ MagoNatCC.dll
    ${File} ${MAGO_SOURCE}\bin\Win32\Release\ MagoNatCC.vsdconfig
  !endif

  ${SetOutPath} "$1\PublicAssemblies"
  ${File} "..\bin\Release\VisualDWizard\obj\" VisualDWizard.dll

  push $1
  Call VSConfigurationChanged

  ; Workaround for extension cache not properly updated
  SetShellVarContext current
  Delete $LocalAppData\Microsoft\VisualStudio\12.0\Extensions\*.cache
  SetShellVarContext all

${MementoSectionEnd}

;--------------------------------
${MementoSection} "Install in VS 2015" SecVS2015

  ;ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" RunDLLRegister ${VS2015_REGISTRY_KEY}'
  ;WriteRegStr ${VS_REGISTRY_ROOT} "${VS2015_REGISTRY_KEY}${VDSETTINGS_KEY}" "DMDInstallDir" $DMDInstallDir
  ${RegisterWin32Exception} ${VS2015_REGISTRY_KEY} "Win32 Exceptions\D Exception"

  ReadRegStr $1 ${VS_REGISTRY_ROOT} "${VS2015_REGISTRY_KEY}" InstallDir
  RMDir /r '$1${EXTENSION_DIR_APP}'
  ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" WritePackageDef ${VS2015_REGISTRY_KEY} $1${EXTENSION_DIR}\visuald.pkgdef'
  ${AddItem} "$1${EXTENSION_DIR}\visuald.pkgdef"

  ${SetOutPath} "$1${EXTENSION_DIR}"
  ${File} ..\nsis\Extensions_vs12\ extension.vsixmanifest
  ${File} ..\nsis\Extensions\ vdlogo.ico
  ${CopyMefExtensions}
  ${AddItem} "$1${EXTENSION_DIR}"

  GetFullPathName /SHORT $0 $INSTDIR
  !insertmacro ReplaceInFile "$1${EXTENSION_DIR}\extension.vsixmanifest" "VDINSTALLPATH" "$0" NoBackup
  !insertmacro ReplaceInFile "$1${EXTENSION_DIR}\extension.vsixmanifest" "VSVERSION" "14" NoBackup
  !insertmacro ReplaceInFile "$1${EXTENSION_DIR}\extension.vsixmanifest" "VDVERSION" "${VERSION_MAJOR}.${VERSION_MINOR}" NoBackup

  !ifdef MAGO
    ${SetOutPath} "$1\..\Packages\Debugger"
    ${File} ${MAGO_SOURCE}\bin\Win32\Release\ MagoNatCC.dll
    ${File} ${MAGO_SOURCE}\bin\Win32\Release\ MagoNatCC.vsdconfig
  !endif

  ${SetOutPath} "$1\PublicAssemblies"
  ${File} "..\bin\Release\VisualDWizard\obj\" VisualDWizard.dll

  push $1
  Call VSConfigurationChanged

  ; Workaround for extension cache not properly updated
  SetShellVarContext current
  Delete $LocalAppData\Microsoft\VisualStudio\14.0\Extensions\*.cache
  SetShellVarContext all

${MementoSectionEnd}

;--------------------------------
${MementoSection} "Install in VS 2017" SecVS2017

  ;ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" RunDLLRegister ${VS2017_REGISTRY_KEY}'
  ;WriteRegStr ${VS_REGISTRY_ROOT} "${VS2017_REGISTRY_KEY}${VDSETTINGS_KEY}" "DMDInstallDir" $DMDInstallDir
  ;${RegisterWin32Exception} ${VS2017_REGISTRY_KEY} "Win32 Exceptions\D Exception"

  ReadRegStr $1 ${VS_REGISTRY_ROOT} "${VS2017_INSTALL_KEY}" "15.0"
  StrCpy $1 "$1Common7\IDE\"
  RMDir /r '$1${EXTENSION_DIR_APP}'
  ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" WritePackageDef ${VS2017_REGISTRY_KEY} $1${EXTENSION_DIR}\visuald.pkgdef'
  ${AddItem} "$1${EXTENSION_DIR}\visuald.pkgdef"

  ${SetOutPath} "$1${EXTENSION_DIR}"
  ${File} ..\nsis\Extensions_vs15\ extension.vsixmanifest
  ${File} ..\nsis\Extensions\ vdlogo.ico
  ${CopyMefExtensions15}
  ${AddItem} "$1${EXTENSION_DIR}"

  GetFullPathName /SHORT $0 $INSTDIR
  !insertmacro ReplaceInFile "$1${EXTENSION_DIR}\extension.vsixmanifest" "VDINSTALLPATH" "$0" NoBackup
  !insertmacro ReplaceInFile "$1${EXTENSION_DIR}\extension.vsixmanifest" "VSVERSION" "15" NoBackup
  !insertmacro ReplaceInFile "$1${EXTENSION_DIR}\extension.vsixmanifest" "VDVERSION" "${VERSION_MAJOR}.${VERSION_MINOR}" NoBackup

  !ifdef MAGO
    ${SetOutPath} "$1..\Packages\Debugger"
    ${File} ${MAGO_SOURCE}\bin\Win32\Release\ MagoNatCC.dll
    ${File} ${MAGO_SOURCE}\bin\Win32\Release\ MagoNatCC.vsdconfig
  !endif

  ${SetOutPath} "$1\PublicAssemblies"
  ${File} "..\bin\Release\VisualDWizard\obj\" VisualDWizard.dll

  push $1
  Call VSConfigurationChanged

${MementoSectionEnd}

;--------------------------------
${MementoSection} "Install in VS 2017 Build Tools" SecVS2017BT

  Call DetectVS2017BuildTools_InstallationFolder
  WriteRegStr HKLM "Software\${APPNAME}" "VS2017BTInstallDir" $1

${MementoSectionEnd}

!ifdef VS2019
;--------------------------------
${MementoSection} "Install in VS 2019" SecVS2019

  ;ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" RunDLLRegister ${VS2019_REGISTRY_KEY}'
  ;WriteRegStr ${VS_REGISTRY_ROOT} "${VS2019_REGISTRY_KEY}${VDSETTINGS_KEY}" "DMDInstallDir" $DMDInstallDir
  ;${RegisterWin32Exception} ${VS2019_REGISTRY_KEY} "Win32 Exceptions\D Exception"

  Call DetectVS2019_InstallationFolder
  WriteRegStr HKLM "Software\${APPNAME}" "VS2019InstallDir" $1

  StrCpy $1 "$1Common7\IDE\"
  RMDir /r '$1${EXTENSION_DIR_APP}'
  ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" WritePackageDef ${VS2019_REGISTRY_KEY} $1${EXTENSION_DIR}\visuald.pkgdef'
  ${AddItem} "$1${EXTENSION_DIR}\visuald.pkgdef"

  ${SetOutPath} "$1${EXTENSION_DIR}"
  ${File} ..\nsis\Extensions_vs15\ extension.vsixmanifest
  ${File} ..\nsis\Extensions\ vdlogo.ico
  ${CopyMefExtensions15}
  ${AddItem} "$1${EXTENSION_DIR}"

  GetFullPathName /SHORT $0 $INSTDIR
  !insertmacro ReplaceInFile "$1${EXTENSION_DIR}\extension.vsixmanifest" "VDINSTALLPATH" "$0" NoBackup
  !insertmacro ReplaceInFile "$1${EXTENSION_DIR}\extension.vsixmanifest" "VSVERSION" "16" NoBackup
  !insertmacro ReplaceInFile "$1${EXTENSION_DIR}\extension.vsixmanifest" "VDVERSION" "${VERSION_MAJOR}.${VERSION_MINOR}" NoBackup

  !ifdef MAGO
    ${SetOutPath} "$1..\Packages\Debugger"
    ${File} ${MAGO_SOURCE}\bin\Win32\Release\ MagoNatCC.dll
    ${File} ${MAGO_SOURCE}\bin\Win32\Release\ MagoNatCC.vsdconfig
  !endif

  ${SetOutPath} "$1\PublicAssemblies"
  ${File} "..\bin\Release\VisualDWizard\obj\" VisualDWizard.dll

  push $1
  Call VSConfigurationChanged

${MementoSectionEnd}

;--------------------------------
${MementoSection} "Install in VS 2019 Build Tools" SecVS2019BT

  Call DetectVS2019BuildTools_InstallationFolder
  WriteRegStr HKLM "Software\${APPNAME}" "VS2019BTInstallDir" $1

${MementoSectionEnd}

!endif

!ifdef VS2022
;--------------------------------
${MementoSection} "Install in VS 2022" SecVS2022

  Push 1
  Call InstallForVS2022

${MementoSectionEnd}

;--------------------------------
${MementoSection} "Install in VS 2022" SecVS2022_2

  Push 2
  Call InstallForVS2022

${MementoSectionEnd}

;--------------------------------
${MementoSection} "Install in VS 2022" SecVS2022_3

  Push 3
  Call InstallForVS2022

${MementoSectionEnd}

;--------------------------------
${MementoSection} "Install in VS 2022" SecVS2022_4

  Push 4
  Call InstallForVS2022

${MementoSectionEnd}

;--------------------------------
${MementoSection} "Install in VS 2022 Build Tools" SecVS2022BT

  Call DetectVS2022BuildTools_InstallationFolder
  WriteRegStr HKLM "Software\${APPNAME}" "VS2022BTInstallDir" $1

${MementoSectionEnd}

!endif

!ifdef VS2026
;--------------------------------
${MementoSection} "Install in VS 2026" SecVS2026

  Push 1
  Call InstallForVS2026

${MementoSectionEnd}

!endif

!ifdef EXPRESS
;--------------------------------
${MementoUnselectedSection} "Install in VC-Express 2008" SecVCExpress2008

  ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" RunDLLRegister ${VCEXP2008_REGISTRY_KEY}'
  ;WriteRegStr ${VS_REGISTRY_ROOT} "${VCEXP2008_REGISTRY_KEY}${VDSETTINGS_KEY}" "DMDInstallDir" $DMDInstallDir
  
${MementoSectionEnd}

;--------------------------------
${MementoUnselectedSection} "Install in VC-Express 2010" SecVCExpress2010

  ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" RunDLLRegister ${VCEXP2010_REGISTRY_KEY}'
  ;WriteRegStr ${VS_REGISTRY_ROOT} "${VCEXP2010_REGISTRY_KEY}${VDSETTINGS_KEY}" "DMDInstallDir" $DMDInstallDir
  
${MementoSectionEnd}
!endif

!macro RegisterPlatform Vxxx Platform
  !define UniqueID ${__LINE__}
  IfFileExists '${Vxxx}\Platforms\${Platform}' +1 NoPlatformDir_${UniqueID}
    ${SetOutPath} "${Vxxx}\Platforms\${Platform}\ImportBefore\Default"
    ${File} ..\msbuild\ImportBefore\Default\ d.props
    ${SetOutPath} "${Vxxx}\Platforms\${Platform}\ImportBefore"
    ${File} ..\msbuild\ImportBefore\ d.props
    ;;; remove file from beta installation
    Delete "${Vxxx}\Platforms\${Platform}\ImportBefore\d.targets"
    ${SetOutPath} "${Vxxx}\Platforms\${Platform}\ImportAfter"
    ${File} ..\msbuild\ImportAfter\ d.targets
    ${File} ..\msbuild\ImportAfter\ general_d.targets
  NoPlatformDir_${UniqueID}:
  !undef UniqueID
!macroend
!define RegisterPlatform "!insertmacro RegisterPlatform"

!macro RegisterIcons VSVer
    WriteRegStr HKCR "VisualStudio.d.${VSVer}" "" "D Source"
    WriteRegStr HKCR "VisualStudio.d.${VSVer}\DefaultIcon" "" "$INSTDIR\msbuild\d2.ico"
    WriteRegStr HKLM "SOFTWARE\Classes\VisualStudio.d.${VSVer}" "" "D Source"
    WriteRegStr HKLM "SOFTWARE\Classes\VisualStudio.d.${VSVer}\DefaultIcon" "" "$INSTDIR\msbuild\d2.ico"
    WriteRegStr ${VS_REGISTRY_ROOT} "SOFTWARE\Microsoft\VisualStudio\${VSVer}\ShellFileAssociations\.d" "" "VisualStudio.d.${VSVer}"
    WriteRegStr HKCR ".d" "" "VisualStudio.d.${VSVer}"
    WriteRegStr HKCR ".d\OpenWithProgIds" "VisualStudio.d.${VSVer}" ""

    WriteRegStr HKCR "VisualStudio.di.${VSVer}" "" "D Interface"
    WriteRegStr HKCR "VisualStudio.di.${VSVer}\DefaultIcon" "" "$INSTDIR\msbuild\di.ico"
    WriteRegStr HKLM "SOFTWARE\Classes\VisualStudio.di.${VSVer}" "" "D Interface"
    WriteRegStr HKLM "SOFTWARE\Classes\VisualStudio.di.${VSVer}\DefaultIcon" "" "$INSTDIR\msbuild\di.ico"
    WriteRegStr ${VS_REGISTRY_ROOT} "SOFTWARE\Microsoft\VisualStudio\${VSVer}\ShellFileAssociations\.di" "" "VisualStudio.di.${VSVer}"
    WriteRegStr HKCR ".di" "" "VisualStudio.di.${VSVer}"
    WriteRegStr HKCR ".di\OpenWithProgIds" "VisualStudio.di.${VSVer}" ""
!macroend
!define RegisterIcons "!insertmacro RegisterIcons"

SectionGroup Components

;--------------------------------
!ifdef MSBUILD
${MementoSection} "MSBuild integration" SecMSBuild

!ifdef VS2026
  SectionGetFlags ${SecVS2026} $2
  IntOp $2 $2 & ${SF_SELECTED}
  IntCmp $2 ${SF_SELECTED} 0 NoVS2026

  Push 1
  Call DetectVS2026_InstallationFolder
  StrCmp $1 "" NoVS2026
    ${RegisterPlatform} "$1\MsBuild\Microsoft\VC\v180" "x64"
    ${RegisterPlatform} "$1\MsBuild\Microsoft\VC\v180" "Win32"
    ${RegisterPlatform} "$1\MsBuild\Microsoft\VC\v180" "ARM64"
    ${RegisterIcons} "18.0"

    !define V180_GENERAL_XML "$1\MsBuild\Microsoft\VC\v180\1033\general.xml"

    ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" GenerateGeneralXML ${V180_GENERAL_XML};$INSTDIR\msbuild\general_d.snippet;$INSTDIR\msbuild\general_d.18.0.xml'
    ${AddItem} "$INSTDIR\msbuild\general_d.18.0.xml"
  NoVS2026:
!endif

!ifdef VS2022
  SectionGetFlags ${SecVS2022} $2
  IntOp $2 $2 & ${SF_SELECTED}
  IntCmp $2 ${SF_SELECTED} 0 NoVS2022

  Push 1
  Call DetectVS2022_InstallationFolder
  StrCmp $1 "" NoVS2022
    ${RegisterPlatform} "$1\MsBuild\Microsoft\VC\v170" "x64"
    ${RegisterPlatform} "$1\MsBuild\Microsoft\VC\v170" "Win32"
    ${RegisterPlatform} "$1\MsBuild\Microsoft\VC\v170" "ARM64"
    ${RegisterIcons} "17.0"

    !define V170_GENERAL_XML "$1\MsBuild\Microsoft\VC\v170\1033\general.xml"

    ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" GenerateGeneralXML ${V170_GENERAL_XML};$INSTDIR\msbuild\general_d.snippet;$INSTDIR\msbuild\general_d.17.0.xml'
    ${AddItem} "$INSTDIR\msbuild\general_d.17.0.xml"
  NoVS2022:

  SectionGetFlags ${SecVS2022_2} $2
  IntOp $2 $2 & ${SF_SELECTED}
  IntCmp $2 ${SF_SELECTED} 0 NoVS2022_2

  Push 2
  Call DetectVS2022_InstallationFolder
  StrCmp $1 "" NoVS2022_2
    ${RegisterPlatform} "$1\MsBuild\Microsoft\VC\v170" "x64"
    ${RegisterPlatform} "$1\MsBuild\Microsoft\VC\v170" "Win32"
    ${RegisterPlatform} "$1\MsBuild\Microsoft\VC\v170" "ARM64"
    ${RegisterIcons} "17.0"

    !define V170_GENERAL_XML_2 "$1\MsBuild\Microsoft\VC\v170\1033\general.xml"

    ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" GenerateGeneralXML ${V170_GENERAL_XML_2};$INSTDIR\msbuild\general_d.snippet;$INSTDIR\msbuild\general2_d.17.0.xml'
    ${AddItem} "$INSTDIR\msbuild\general2_d.17.0.xml"
  NoVS2022_2:

  SectionGetFlags ${SecVS2022_3} $2
  IntOp $2 $2 & ${SF_SELECTED}
  IntCmp $2 ${SF_SELECTED} 0 NoVS2022_3

  Push 3
  Call DetectVS2022_InstallationFolder
  StrCmp $1 "" NoVS2022_3
    ${RegisterPlatform} "$1\MsBuild\Microsoft\VC\v170" "x64"
    ${RegisterPlatform} "$1\MsBuild\Microsoft\VC\v170" "Win32"
    ${RegisterPlatform} "$1\MsBuild\Microsoft\VC\v170" "ARM64"
    ${RegisterIcons} "17.0"

    !define V170_GENERAL_XML_3 "$1\MsBuild\Microsoft\VC\v170\1033\general.xml"

    ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" GenerateGeneralXML ${V170_GENERAL_XML_3};$INSTDIR\msbuild\general_d.snippet;$INSTDIR\msbuild\general3_d.17.0.xml'
    ${AddItem} "$INSTDIR\msbuild\general3_d.17.0.xml"
  NoVS2022_3:

  SectionGetFlags ${SecVS2022_4} $2
  IntOp $2 $2 & ${SF_SELECTED}
  IntCmp $2 ${SF_SELECTED} 0 NoVS2022_4

  Push 4
  Call DetectVS2022_InstallationFolder
  StrCmp $1 "" NoVS2022_4
    ${RegisterPlatform} "$1\MsBuild\Microsoft\VC\v170" "x64"
    ${RegisterPlatform} "$1\MsBuild\Microsoft\VC\v170" "Win32"
    ${RegisterPlatform} "$1\MsBuild\Microsoft\VC\v170" "ARM64"
    ${RegisterIcons} "17.0"

    !define V170_GENERAL_XML_4 "$1\MsBuild\Microsoft\VC\v170\1033\general.xml"

    ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" GenerateGeneralXML ${V170_GENERAL_XML_4};$INSTDIR\msbuild\general_d.snippet;$INSTDIR\msbuild\general4_d.17.0.xml'
    ${AddItem} "$INSTDIR\msbuild\general4_d.17.0.xml"
  NoVS2022_4:

  SectionGetFlags ${SecVS2022BT} $2
  IntOp $2 $2 & ${SF_SELECTED}
  IntCmp $2 ${SF_SELECTED} 0 NoVS2022BT

  Call DetectVS2022BuildTools_InstallationFolder
  StrCmp $1 "" NoVS2022BT
    ${RegisterPlatform} "$1\Common7\IDE\VC\VCTargets" "x64"
    ${RegisterPlatform} "$1\Common7\IDE\VC\VCTargets" "Win32"
    ${RegisterPlatform} "$1\Common7\IDE\VC\VCTargets" "ARM64"
    ${RegisterIcons} "17.0"

    !define V170BT_GENERAL_XML "$1\Common7\IDE\VC\VCTargets\1033\general.xml"

    ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" GenerateGeneralXML ${V170BT_GENERAL_XML};$INSTDIR\msbuild\general_d.snippet;$INSTDIR\msbuild\general_d.17bt.0.xml'
    ${AddItem} "$INSTDIR\msbuild\general_d.17bt.0.xml"

  NoVS2022BT:

!endif

!ifdef VS2019
  SectionGetFlags ${SecVS2019} $2
  IntOp $2 $2 & ${SF_SELECTED}
  IntCmp $2 ${SF_SELECTED} 0 NoVS2019

  Call DetectVS2019_InstallationFolder
  StrCmp $1 "" NoVS2019
    ${RegisterPlatform} "$1\MsBuild\Microsoft\VC\v160" "x64"
    ${RegisterPlatform} "$1\MsBuild\Microsoft\VC\v160" "Win32"
    ${RegisterIcons} "16.0"

    !define V160_GENERAL_XML "$1\MsBuild\Microsoft\VC\v160\1033\general.xml"

    ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" GenerateGeneralXML ${V160_GENERAL_XML};$INSTDIR\msbuild\general_d.snippet;$INSTDIR\msbuild\general_d.16.0.xml'
    ${AddItem} "$INSTDIR\msbuild\general_d.16.0.xml"

  NoVS2019:

  SectionGetFlags ${SecVS2019BT} $2
  IntOp $2 $2 & ${SF_SELECTED}
  IntCmp $2 ${SF_SELECTED} 0 NoVS2019BT

  Call DetectVS2019BuildTools_InstallationFolder
  StrCmp $1 "" NoVS2019BT
    ${RegisterPlatform} "$1\Common7\IDE\VC\VCTargets" "x64"
    ${RegisterPlatform} "$1\Common7\IDE\VC\VCTargets" "Win32"
    ${RegisterIcons} "16.0"

    !define V160BT_GENERAL_XML "$1\Common7\IDE\VC\VCTargets\1033\general.xml"

    ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" GenerateGeneralXML ${V160BT_GENERAL_XML};$INSTDIR\msbuild\general_d.snippet;$INSTDIR\msbuild\general_d.16bt.0.xml'
    ${AddItem} "$INSTDIR\msbuild\general_d.16bt.0.xml"

  NoVS2019BT:

!endif

  SectionGetFlags ${SecVS2017BT} $2
  IntOp $2 $2 & ${SF_SELECTED}
  IntCmp $2 ${SF_SELECTED} 0 NoVS2017BT

  Call DetectVS2017BuildTools_InstallationFolder
  StrCmp $1 "" NoVS2017BT
    ${RegisterPlatform} "$1\Common7\IDE\VC\VCTargets" "x64"
    ${RegisterPlatform} "$1\Common7\IDE\VC\VCTargets" "Win32"
    ${RegisterIcons} "15.0"

    !define V150BT_GENERAL_XML "$1\Common7\IDE\VC\VCTargets\1033\general.xml"

    ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" GenerateGeneralXML ${V150BT_GENERAL_XML};$INSTDIR\msbuild\general_d.snippet;$INSTDIR\msbuild\general_d.15bt.0.xml'
    ${AddItem} "$INSTDIR\msbuild\general_d.15bt.0.xml"

  NoVS2017BT:

  SectionGetFlags ${SecVS2017} $2
  IntOp $2 $2 & ${SF_SELECTED}
  IntCmp $2 ${SF_SELECTED} 0 NoVS2017

  ReadRegStr $1 ${VS_REGISTRY_ROOT} "${VS2017_INSTALL_KEY}" "15.0"
  IfErrors NoVS2017
    ${RegisterPlatform} "$1\Common7\IDE\VC\VCTargets" "x64"
    ${RegisterPlatform} "$1\Common7\IDE\VC\VCTargets" "Win32"
    ${RegisterIcons} "15.0"

    !define V150_GENERAL_XML "$1\Common7\IDE\VC\VCTargets\1033\general.xml"

    ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" GenerateGeneralXML ${V150_GENERAL_XML};$INSTDIR\msbuild\general_d.snippet;$INSTDIR\msbuild\general_d.15.0.xml'
    ${AddItem} "$INSTDIR\msbuild\general_d.15.0.xml"

  NoVS2017:

  SectionGetFlags ${SecVS2015} $2
  IntOp $2 $2 & ${SF_SELECTED}
  IntCmp $2 ${SF_SELECTED} 0 NoMSBuild14

  ReadRegStr $1 HKLM "SOFTWARE\Microsoft\MSBuild\ToolsVersions\14.0" MSBuildToolsRoot
  IfErrors NoMSBuild14
    ${RegisterPlatform} "$1\Microsoft.Cpp\v4.0\V140" "x64"
    ${RegisterPlatform} "$1\Microsoft.Cpp\v4.0\V140" "Win32"
    ${RegisterIcons} "14.0"

    !define V140_GENERAL_XML "$1\Microsoft.Cpp\v4.0\V140\1033\general.xml"

    ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" GenerateGeneralXML ${V140_GENERAL_XML};$INSTDIR\msbuild\general_d.snippet;$INSTDIR\msbuild\general_d.14.0.xml'
    ${AddItem} "$INSTDIR\msbuild\general_d.14.0.xml"

  NoMSBuild14:

  SectionGetFlags ${SecVS2013} $2
  IntOp $2 $2 & ${SF_SELECTED}
  IntCmp $2 ${SF_SELECTED} 0 NoMSBuild12

  ReadRegStr $1 HKLM "SOFTWARE\Microsoft\MSBuild\ToolsVersions\12.0" MSBuildToolsRoot
  IfErrors NoMSBuild12
    ${RegisterPlatform} "$1\Microsoft.Cpp\v4.0\V120" "x64"
    ${RegisterPlatform} "$1\Microsoft.Cpp\v4.0\V120" "Win32"
    ${RegisterIcons} "12.0"

    !define V120_GENERAL_XML "$1\Microsoft.Cpp\v4.0\V120\1033\general.xml"

    ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" GenerateGeneralXML ${V120_GENERAL_XML};$INSTDIR\msbuild\general_d.snippet;$INSTDIR\msbuild\general_d.12.0.xml'
    ${AddItem} "$INSTDIR\msbuild\general_d.12.0.xml"

  NoMSBuild12:

${MementoSectionEnd}
!endif

!ifdef CV2PDB
;--------------------------------
${MementoSection} "cv2pdb" SecCv2pdb

  ${SetOutPath} "$INSTDIR\cv2pdb"
  ${File} ..\..\..\cv2pdb\trunk\ autoexp.expand
  ${File} ..\..\..\cv2pdb\trunk\ autoexp.visualizer
  ${File} ..\..\..\cv2pdb\trunk\bin\Release\ cv2pdb.exe
  ${File} ..\..\..\cv2pdb\trunk\bin\Release\ dviewhelper.dll
  ${File} ..\..\..\cv2pdb\trunk\bin\Release\ dumplines.exe
  ${File} ..\..\..\cv2pdb\trunk\ README.MD
  ${File} ..\..\..\cv2pdb\trunk\ LICENSE
  ${File} ..\..\..\cv2pdb\trunk\ CHANGES
  ${File} ..\..\..\cv2pdb\trunk\ VERSION
  ${File} ..\..\..\cv2pdb\trunk\ FEATURES
  ${File} ..\..\..\cv2pdb\trunk\ INSTALL
  ${File} ..\..\..\cv2pdb\trunk\ TODO

  GetFullPathName /SHORT $0 $INSTDIR
  !insertmacro ReplaceInFile "$INSTDIR\cv2pdb\autoexp.expand" "dviewhelper" "$0\cv2pdb\DViewHelper" NoBackup

!ifdef VS_NET
  Push ${SecVS_NET}
  Push ${VS_NET_REGISTRY_KEY}
  Call PatchAutoExp
!endif
  
  Push ${SecVS2005}
  Push ${VS2005_REGISTRY_KEY}
  Call PatchAutoExp
  
  Push ${SecVS2008}
  Push ${VS2008_REGISTRY_KEY}
  Call PatchAutoExp
  
  Push ${SecVS2010}
  Push ${VS2010_REGISTRY_KEY}
  Call PatchAutoExp
  
  Push ${SecVS2012}
  Push ${VS2012_REGISTRY_KEY}
  Call PatchAutoExp
  
  Push ${SecVS2013}
  Push ${VS2013_REGISTRY_KEY}
  Call PatchAutoExp
  
  Push ${SecVS2015}
  Push ${VS2015_REGISTRY_KEY}
  Call PatchAutoExp
  
  Push ${SecVS2017}
  Push ${VS2017_REGISTRY_KEY}
  Call PatchAutoExp
  
${MementoSectionEnd}
!endif

!ifdef MAGO
;--------------------------------
${MementoSection} "mago" SecMago

  ${SetOutPath} "$INSTDIR\Mago"
  ${File} ${MAGO_SOURCE}\bin\Win32\Release\ MagoNatDE.dll
  ${File} ${MAGO_SOURCE}\bin\Win32\Release\ udis86.dll
  ${File} ${MAGO_SOURCE}\bin\x64\Release\ MagoRemote.exe
  ${File} ${MAGO_SOURCE}\bin\x64\Release\ MagoGC64.dll
  ${File} ${MAGO_SOURCE}\bin\Win32\Release\ MagoGC32.dll
  ${File} "${MAGO_SOURCE}\bin\x64\Release LDC\" MagoGC64_LDC.dll
  ${File} "${MAGO_SOURCE}\bin\Win32\Release LDC\" MagoGC32_LDC.dll
  ${File} ${MAGO_SOURCE}\ LICENSE.TXT
  ${File} ${MAGO_SOURCE}\ NOTICE.TXT

  ${SetOutPath} "$INSTDIR\vscode"
  ${File} ${MAGO_SOURCE}\bin\Win32\Release\ MagoNatCC.dll
  ${File} ${MAGO_SOURCE}\bin\Win32\Release\ MagoNatCC.vsdconfig
  ${File} ${MAGO_SOURCE}\EED\MagoNatCC\     .vsdbg-config.json

  ${SetOutPath} "$INSTDIR\Mago\x64"
  ${File} ${MAGO_SOURCE}\bin\x64\Release\ mago-mi.exe
  ${File} ${MAGO_SOURCE}\bin\x64\Release\ udis86.dll
  ${File} ${MAGO_SOURCE}\bin\x64\Release\ MagoNatDE.dll
  ${File} "$%VSINSTALLDIR%\DIA SDK\bin\amd64\" msdia140.dll

  ExecWait '$SYSDIR\regsvr32 /s "$INSTDIR\Mago\MagoNatDE.dll"'
  ${If} ${RunningX64}
    ${DisableX64FSRedirection}
    ExecWait '"$SYSDIR\regsvr32.exe" /s "$INSTDIR\Mago\x64\MagoNatDE.dll"'
    ${EnableX64FSRedirection}
  ${EndIf}

!ifdef VS_NET
  Push ${SecVS_NET}
  Push ${VS_NET_REGISTRY_KEY}
  Call RegisterMago
!endif
  
  Push ${SecVS2005}
  Push ${VS2005_REGISTRY_KEY}
  Call RegisterMago
  
  Push ${SecVS2008}
  Push ${VS2008_REGISTRY_KEY}
  Call RegisterMago
  
  Push ${SecVS2010}
  Push ${VS2010_REGISTRY_KEY}
  Call RegisterMago
  
  Push ${SecVS2012}
  Push ${VS2012_REGISTRY_KEY}
  Call RegisterMago
  
  Push ${SecVS2013}
  Push ${VS2013_REGISTRY_KEY}
  Call RegisterMago
  
  Push ${SecVS2015}
  Push ${VS2015_REGISTRY_KEY}
  Call RegisterMago
  
;  Push ${SecVS2017}
;  Push ${VS2017_REGISTRY_KEY}
;  Call RegisterMago
  
  WriteRegStr HKLM "SOFTWARE\Wow6432Node\MagoDebugger" "Remote_x64" "$INSTDIR\Mago\MagoRemote.exe"
  WriteRegStr HKLM "SOFTWARE\Wow6432Node\MagoDebugger" "MagoGC32.dll" "$INSTDIR\Mago\MagoGC32.dll"
  WriteRegStr HKLM "SOFTWARE\Wow6432Node\MagoDebugger" "MagoGC64.dll" "$INSTDIR\Mago\MagoGC64.dll"

${MementoSectionEnd}

;--------------------------------
${MementoSection} "add mago as VSCode debug extension" SecMagoVSCode

  SectionGetFlags ${SecMago} $2
  IntOp $2 $2 & ${SF_SELECTED}
  IntCmp $2 ${SF_SELECTED} 0 NoVSCode

  Push 1
  Call DetectVSCodeCPPExtension
  StrCmp $0 "0" NoVSCode

    CreateDirectory "$PROFILE\.cppvsdbg\extensions"
    FileOpen $0 "$PROFILE\.cppvsdbg\extensions\mago.link" "w"
    FileWrite $0 "$INSTDIR\mago\vscode$\r$\n"
    FileClose $0

  NoVSCode:

${MementoSectionEnd}

!endif

SectionGroupEnd ; Components

${MementoSectionDone}

Section -closelogfile
 FileClose $UninstLog
 SetFileAttributes "$INSTDIR\${UninstLog}" READONLY|SYSTEM|HIDDEN
SectionEnd

 ;--------------------------------
;Descriptions

  ;Language strings
  LangString DESC_SecPackage ${LANG_ENGLISH} "The package containing the language service."
!ifdef DMD
  LangString DESC_DMD       ${LANG_ENGLISH} "Install the reference compiler DMD ${DMD_VERSION}"
!endif
!ifdef LDC
  LangString DESC_LDC       ${LANG_ENGLISH} "Install the LLVM-based compiler LDC ${LDC_VERSION}"
!endif
!ifdef VS_NET
  LangString DESC_SecVS_NET ${LANG_ENGLISH} "Register for usage in Visual Studio .NET"
!endif
  LangString DESC_SecVS2005 ${LANG_ENGLISH} "Register for usage in Visual Studio 2005."
  LangString DESC_SecVS2008 ${LANG_ENGLISH} "Register for usage in Visual Studio 2008."
  LangString DESC_SecVS2010 ${LANG_ENGLISH} "Register for usage in Visual Studio 2010."
  LangString DESC_SecVS2012 ${LANG_ENGLISH} "Register for usage in Visual Studio 2012."
  LangString DESC_SecVS2013 ${LANG_ENGLISH} "Register for usage in Visual Studio 2013."
  LangString DESC_SecVS2015 ${LANG_ENGLISH} "Register for usage in Visual Studio 2015."
  LangString DESC_SecVS2017 ${LANG_ENGLISH} "Register for usage in Visual Studio 2017."
  LangString DESC_SecVS2019 ${LANG_ENGLISH} "Register for usage in Visual Studio 2019."
  LangString DESC_SecVS2022 ${LANG_ENGLISH} "Register for usage in Visual Studio 2022."
  LangString DESC_SecVS2026 ${LANG_ENGLISH} "Register for usage in Visual Studio 2026."
  LangString DESC_SecVS2017BT ${LANG_ENGLISH} "Register for usage in Visual Studio 2017 Build Tools."
  LangString DESC_SecVS2019BT ${LANG_ENGLISH} "Register for usage in Visual Studio 2019 Build Tools."
  LangString DESC_SecVS2022BT ${LANG_ENGLISH} "Register for usage in Visual Studio 2022 Build Tools."
!ifdef EXPRESS
  LangString DESC_SecVCExpress2008 ${LANG_ENGLISH} "Register for usage in Visual C++ Express 2008 (experimental and unusable)."
  LangString DESC_SecVCExpress2010 ${LANG_ENGLISH} "Register for usage in Visual C++ Express 2010 (experimental and unusable)."
!endif
!ifdef CV2PDB
  LangString DESC_SecCv2pdb ${LANG_ENGLISH} "cv2pdb is necessary to debug Win32 executables in Visual Studio."
  LangString DESC_SecCv2pdb2 ${LANG_ENGLISH} "$\r$\nOnly necessary for legacy versions of DMD."
!endif  
!ifdef MAGO
  LangString DESC_SecMago ${LANG_ENGLISH} "Mago is a debug engine especially designed for the D-Language."
  LangString DESC_SecMago2 ${LANG_ENGLISH} "$\r$\nMago is written by Aldo Nunez. Distributed under the Apache License Version 2.0. See www.dsource.org/projects/mago_debugger"
  LangString DESC_SecMagoVSCode ${LANG_ENGLISH} "Intergrate Mago with the VSCode Microsoft cpptool debug engine."
!endif  
!ifdef MSBUILD
  LangString DESC_SecMSBuild ${LANG_ENGLISH} "MSBuild integration into VC++ projects in VS 2013-2026"
!endif  

  ;Assign language strings to sections
  !insertmacro MUI_FUNCTION_DESCRIPTION_BEGIN
    !insertmacro MUI_DESCRIPTION_TEXT ${SecPackage} $(DESC_SecPackage)
!ifdef DMD
    !insertmacro MUI_DESCRIPTION_TEXT ${SecDMD} $(DESC_DMD)
!endif
!ifdef LDC
    !insertmacro MUI_DESCRIPTION_TEXT ${SecLDC} $(DESC_LDC)
!endif
!ifdef VS_NET
    !insertmacro MUI_DESCRIPTION_TEXT ${SecVS_NET} $(DESC_SecVS_NET)
!endif
    !insertmacro MUI_DESCRIPTION_TEXT ${SecVS2005} $(DESC_SecVS2005)
    !insertmacro MUI_DESCRIPTION_TEXT ${SecVS2008} $(DESC_SecVS2008)
    !insertmacro MUI_DESCRIPTION_TEXT ${SecVS2010} $(DESC_SecVS2010)
    !insertmacro MUI_DESCRIPTION_TEXT ${SecVS2012} $(DESC_SecVS2012)
    !insertmacro MUI_DESCRIPTION_TEXT ${SecVS2013} $(DESC_SecVS2013)
    !insertmacro MUI_DESCRIPTION_TEXT ${SecVS2015} $(DESC_SecVS2015)
    !insertmacro MUI_DESCRIPTION_TEXT ${SecVS2017} $(DESC_SecVS2017)
    !insertmacro MUI_DESCRIPTION_TEXT ${SecVS2019} $(DESC_SecVS2019)
    !insertmacro MUI_DESCRIPTION_TEXT ${SecVS2022} $(DESC_SecVS2022)
    !insertmacro MUI_DESCRIPTION_TEXT ${SecVS2022_2} $(DESC_SecVS2022)
    !insertmacro MUI_DESCRIPTION_TEXT ${SecVS2022_3} $(DESC_SecVS2022)
    !insertmacro MUI_DESCRIPTION_TEXT ${SecVS2022_4} $(DESC_SecVS2022)
    !insertmacro MUI_DESCRIPTION_TEXT ${SecVS2026} $(DESC_SecVS2026)
    !insertmacro MUI_DESCRIPTION_TEXT ${SecVS2017BT} $(DESC_SecVS2017BT)
    !insertmacro MUI_DESCRIPTION_TEXT ${SecVS2019BT} $(DESC_SecVS2019BT)
    !insertmacro MUI_DESCRIPTION_TEXT ${SecVS2022BT} $(DESC_SecVS2022BT)
!ifdef EXPRESS
    !insertmacro MUI_DESCRIPTION_TEXT ${SecVCExpress2008} $(DESC_SecVCExpress2008)
    !insertmacro MUI_DESCRIPTION_TEXT ${SecVCExpress2008} $(DESC_SecVCExpress2010)
!endif
!ifdef CV2PDB
    !insertmacro MUI_DESCRIPTION_TEXT ${SecCv2pdb} $(DESC_SecCv2pdb)$(DESC_SecCv2pdb2)
!endif
!ifdef MAGO
    !insertmacro MUI_DESCRIPTION_TEXT ${SecMago} $(DESC_SecMago)$(DESC_SecMago2)
    !insertmacro MUI_DESCRIPTION_TEXT ${SecMagoVSCode} $(DESC_SecMagoVSCode)
!endif
!ifdef MSBUILD
    !insertmacro MUI_DESCRIPTION_TEXT ${SecMSBuild} $(DESC_SecMSBuild)
!endif
  !insertmacro MUI_FUNCTION_DESCRIPTION_END


;--------------------------------
;Uninstaller Section

Section "Uninstall"

!ifdef VS_NET
  ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" RunDLLUnregister ${VS_NET_REGISTRY_KEY}'
!endif
  ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" RunDLLUnregister ${VS2005_REGISTRY_KEY}'
  ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" RunDLLUnregister ${VS2008_REGISTRY_KEY}'
  ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" RunDLLUnregister ${VS2010_REGISTRY_KEY}'
  ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" RunDLLUnregister ${VS2012_REGISTRY_KEY}'
  ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" RunDLLUnregister ${VS2013_REGISTRY_KEY}'
  ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" RunDLLUnregister ${VS2015_REGISTRY_KEY}'
  ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" RunDLLUnregister ${VS2017_REGISTRY_KEY}'
!ifdef EXPRESS
  ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" RunDLLUnregister ${VCEXP2008_REGISTRY_KEY}'
  ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" RunDLLUnregister ${VCEXP2010_REGISTRY_KEY}'
!endif

!ifdef VS2026
  ReadRegStr $1 HKLM "Software\${APPNAME}" "VS2026InstallDir"
  StrCmp $1 "" NoVS2026pkgdef
    StrCpy $1 "$1Common7\IDE"
    IfFileExists '$1${EXTENSION_DIR_APP}' +1 NoVS2026ExtensionDir
      Push $1
      Call un.VSConfigurationChanged
    NoVS2026ExtensionDir:
    RMDir /r '$1${EXTENSION_DIR_APP}'
    RMDir '$1${EXTENSION_DIR_ROOT}'
  NoVS2026pkgdef:
!endif

!ifdef VS2022
  ReadRegStr $1 HKLM "Software\${APPNAME}" "VS2022InstallDir"
  StrCmp $1 "" NoVS2022pkgdef
    StrCpy $1 "$1Common7\IDE"
    IfFileExists '$1${EXTENSION_DIR_APP}' +1 NoVS2022ExtensionDir
      Push $1
      Call un.VSConfigurationChanged
    NoVS2022ExtensionDir:
    RMDir /r '$1${EXTENSION_DIR_APP}'
    RMDir '$1${EXTENSION_DIR_ROOT}'
  NoVS2022pkgdef:
!endif

!ifdef VS2019
  ReadRegStr $1 HKLM "Software\${APPNAME}" "VS2019InstallDir"
  StrCmp $1 "" NoVS2019pkgdef
    StrCpy $1 "$1Common7\IDE"
    IfFileExists '$1${EXTENSION_DIR_APP}' +1 NoVS2019ExtensionDir
      Push $1
      Call un.VSConfigurationChanged
    NoVS2019ExtensionDir:
    RMDir /r '$1${EXTENSION_DIR_APP}'
    RMDir '$1${EXTENSION_DIR_ROOT}'
  NoVS2019pkgdef:
!endif

  ; VS2017 Build Tools only adds msbuild files, automatically removed

  ReadRegStr $1 ${VS_REGISTRY_ROOT} "${VS2017_INSTALL_KEY}" "15.0"
  IfErrors NoVS2017pkgdef
    StrCpy $1 "$1Common7\IDE"
    IfFileExists '$1${EXTENSION_DIR_APP}' +1 NoVS2017ExtensionDir
      Push $1
      Call un.VSConfigurationChanged
    NoVS2017ExtensionDir:
    RMDir /r '$1${EXTENSION_DIR_APP}'
    RMDir '$1${EXTENSION_DIR_ROOT}'
  NoVS2017pkgdef:
  
  ReadRegStr $1 ${VS_REGISTRY_ROOT} "${VS2015_REGISTRY_KEY}" InstallDir
  IfErrors NoVS2015pkgdef
    IfFileExists '$1${EXTENSION_DIR_APP}' +1 NoVS2015ExtensionDir
      Push $1
      Call un.VSConfigurationChanged

      ; Workaround for extension cache not properly updated
      SetShellVarContext current
      Delete $LocalAppData\Microsoft\VisualStudio\14.0\Extensions\*.cache
      SetShellVarContext all
    NoVS2015ExtensionDir:
    RMDir /r '$1${EXTENSION_DIR_APP}'
    RMDir '$1${EXTENSION_DIR_ROOT}'
  NoVS2015pkgdef:
  
  ReadRegStr $1 ${VS_REGISTRY_ROOT} "${VS2013_REGISTRY_KEY}" InstallDir
  IfErrors NoVS2013pkgdef
    IfFileExists '$1${EXTENSION_DIR_APP}' +1 NoVS2013ExtensionDir
      Push $1
      Call un.VSConfigurationChanged
    NoVS2013ExtensionDir:
    RMDir /r '$1${EXTENSION_DIR_APP}'
    RMDir '$1${EXTENSION_DIR_ROOT}'
  NoVS2013pkgdef:
  
  ReadRegStr $1 ${VS_REGISTRY_ROOT} "${VS2012_REGISTRY_KEY}" InstallDir
  IfErrors NoVS2012pkgdef
    RMDir /r '$1${EXTENSION_DIR_APP}'
    RMDir '$1${EXTENSION_DIR_ROOT}'
  NoVS2012pkgdef:
  
  ReadRegStr $1 ${VS_REGISTRY_ROOT} "${VS2010_REGISTRY_KEY}" InstallDir
  IfErrors NoVS2010pkgdef
    RMDir /r '$1${EXTENSION_DIR_APP}'
    RMDir '$1${EXTENSION_DIR_ROOT}'
  NoVS2010pkgdef:

!ifdef CV2PDB
!ifdef VS_NET
  Push ${VS_NET_REGISTRY_KEY}
  Call un.PatchAutoExp
!endif
  
  Push ${VS2005_REGISTRY_KEY}
  Call un.PatchAutoExp
  
  Push ${VS2008_REGISTRY_KEY}
  Call un.PatchAutoExp
  
  Push ${VS2010_REGISTRY_KEY}
  Call un.PatchAutoExp

  Push ${VS2012_REGISTRY_KEY}
  Call un.PatchAutoExp

  Push ${VS2013_REGISTRY_KEY}
  Call un.PatchAutoExp

  Push ${VS2015_REGISTRY_KEY}
  Call un.PatchAutoExp

  Push ${VS2017_REGISTRY_KEY}
  Call un.PatchAutoExp

  ; autoexp.dat long gone, ignore for VS2019 or later

!endif

!ifdef VS_NET
  DeleteRegKey ${VS_REGISTRY_ROOT}   "${VS_NET_REGISTRY_KEY}\${WIN32_EXCEPTION_KEY}\Win32 Exceptions\D Exception"
!endif
  DeleteRegKey ${VS_REGISTRY_ROOT}   "${VS2005_REGISTRY_KEY}\${WIN32_EXCEPTION_KEY}\Win32 Exceptions\D Exception"
  DeleteRegKey ${VS_REGISTRY_ROOT}   "${VS2008_REGISTRY_KEY}\${WIN32_EXCEPTION_KEY}\Win32 Exceptions\D Exception"
  DeleteRegKey ${VS_REGISTRY_ROOT}   "${VS2010_REGISTRY_KEY}\${WIN32_EXCEPTION_KEY}\Win32 Exceptions\D Exception"
  DeleteRegKey ${VS_REGISTRY_ROOT}   "${VS2012_REGISTRY_KEY}\${WIN32_EXCEPTION_KEY}\Win32 Exceptions\D Exception"
  DeleteRegKey ${VS_REGISTRY_ROOT}   "${VS2013_REGISTRY_KEY}\${WIN32_EXCEPTION_KEY}\Win32 Exceptions\D Exception"
  DeleteRegKey ${VS_REGISTRY_ROOT}   "${VS2015_REGISTRY_KEY}\${WIN32_EXCEPTION_KEY}\Win32 Exceptions\D Exception"
  DeleteRegKey ${VS_REGISTRY_ROOT}   "${VS2017_REGISTRY_KEY}\${WIN32_EXCEPTION_KEY}\Win32 Exceptions\D Exception"
  ; DeleteRegKey ${VS_REGISTRY_ROOT}   "${VS2019_REGISTRY_KEY}\${WIN32_EXCEPTION_KEY}\Win32 Exceptions\D Exception"

!ifdef MAGO
  ExecWait '$SYSDIR\regsvr32 /u /s "$INSTDIR\Mago\MagoNatDE.dll"'
  
!ifdef VS_NET
  Push ${VS_NET_REGISTRY_KEY}
  Call un.RegisterMago
!endif
  
  Push ${VS2005_REGISTRY_KEY}
  Call un.RegisterMago
  
  Push ${VS2008_REGISTRY_KEY}
  Call un.RegisterMago
  
  Push ${VS2010_REGISTRY_KEY}
  Call un.RegisterMago

  Push ${VS2012_REGISTRY_KEY}
  Call un.RegisterMago

  Push ${VS2013_REGISTRY_KEY}
  Call un.RegisterMago

  Push ${VS2015_REGISTRY_KEY}
  Call un.RegisterMago

;  Push ${VS2017_REGISTRY_KEY}
;  Call un.RegisterMago

  Delete "$PROFILE\.cppvsdbg\extensions\mago.link"
  RMDir "$PROFILE\.cppvsdbg\extensions"
  RMDir "$PROFILE\.cppvsdbg"

!endif

  Call un.RegisterIVDServer
  Call un.RegisterVDServer
  Call un.RegisterDMDServer
  Call un.RegisterDParser

  Call un.installedFiles
  ;ADD YOUR OWN FILES HERE...
  RMDir /r "$INSTDIR\Templates"

!ifdef MSBUILD
  DeleteRegKey HKCR "VisualStudio.d.12.0"
  DeleteRegKey ${VS_REGISTRY_ROOT} "SOFTWARE\Microsoft\VisualStudio\12.0\ShellFileAssociations\.d"
  DeleteRegKey HKCR "VisualStudio.d.14.0"
  DeleteRegKey ${VS_REGISTRY_ROOT} "SOFTWARE\Microsoft\VisualStudio\14.0\ShellFileAssociations\.d"
!endif

  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"

  DeleteRegKey ${UNINSTALL_REGISTRY_ROOT} "${UNINSTALL_REGISTRY_KEY}"
  DeleteRegKey HKLM "SOFTWARE\${APPNAME}"
  DeleteRegKey HKCU "Software\${APPNAME}"
  ; /ifempty 

SectionEnd

;--------------------------------
Function .onInstSuccess

  ${MementoSectionSave}

FunctionEnd

;--------------------------------
Function .onInit

  ${MementoSectionRestore}

!ifdef VS_NET
  ; detect VS.NET
  ClearErrors
  ReadRegStr $1 ${VS_REGISTRY_ROOT} "${VS_NET_REGISTRY_KEY}" InstallDir
  IfErrors 0 Installed_VS_NET
    SectionSetFlags ${SecVS_NET} ${SF_RO}
    SectionSetText ${SecVS_NET} ""
  Installed_VS_NET:
!endif
  
  ; detect VS2005
  ClearErrors
  ReadRegStr $1 ${VS_REGISTRY_ROOT} "${VS2005_REGISTRY_KEY}" InstallDir
  IfErrors 0 Installed_VS2005
    SectionSetFlags ${SecVS2005} ${SF_RO}
    SectionSetText ${SecVS2005} ""
  Installed_VS2005:
  
  ; detect VS2008
  ClearErrors
  ReadRegStr $1 ${VS_REGISTRY_ROOT} "${VS2008_REGISTRY_KEY}" InstallDir
  IfErrors 0 Installed_VS2008
    SectionSetFlags ${SecVS2008} ${SF_RO}
    SectionSetText ${SecVS2008} ""
  Installed_VS2008:

  ; detect VS2010
  ClearErrors
  ReadRegStr $1 ${VS_REGISTRY_ROOT} "${VS2010_REGISTRY_KEY}" InstallDir
  IfErrors 0 Installed_VS2010
    SectionSetFlags ${SecVS2010} ${SF_RO}
    SectionSetText ${SecVS2010} ""
  Installed_VS2010:

  ; detect VS2012
  ClearErrors
  ReadRegStr $1 ${VS_REGISTRY_ROOT} "${VS2012_REGISTRY_KEY}" InstallDir
  IfErrors 0 Installed_VS2012
    SectionSetFlags ${SecVS2012} ${SF_RO}
    SectionSetText ${SecVS2012} ""
  Installed_VS2012:

  ; detect VS2013
  ClearErrors
  ReadRegStr $1 ${VS_REGISTRY_ROOT} "${VS2013_REGISTRY_KEY}" InstallDir
  IfErrors 0 Installed_VS2013
    SectionSetFlags ${SecVS2013} ${SF_RO}
    SectionSetText ${SecVS2013} ""
  Installed_VS2013:

  ; detect VS2015
  ClearErrors
  ReadRegStr $1 ${VS_REGISTRY_ROOT} "${VS2015_REGISTRY_KEY}" InstallDir
  IfErrors 0 Installed_VS2015
    SectionSetFlags ${SecVS2015} ${SF_RO}
    SectionSetText ${SecVS2015} ""
  Installed_VS2015:

  ; detect VS2017
  ClearErrors
  ReadRegStr $1 ${VS_REGISTRY_ROOT} "${VS2017_INSTALL_KEY}" "15.0"
  IfErrors 0 Installed_VS2017
    SectionSetFlags ${SecVS2017} ${SF_RO}
  Installed_VS2017:

  ; detect VS2017 Build Tools
  ClearErrors
  Call DetectVS2017BuildTools_InstallationFolder
  StrCmp $1 "" 0 Installed_VS2017BT
    SectionSetFlags ${SecVS2017BT} ${SF_RO}
    SectionSetText ${SecVS2017BT} ""
  Installed_VS2017BT:

!ifdef VS2019
  ; detect VS2019
  ClearErrors
  Call DetectVS2019_InstallationFolder
  StrCmp $1 "" 0 Installed_VS2019
    SectionSetFlags ${SecVS2019} ${SF_RO}
  Installed_VS2019:

  ; detect VS2019 Build Tools
  ClearErrors
  Call DetectVS2019BuildTools_InstallationFolder
  StrCmp $1 "" 0 Installed_VS2019BT
    SectionSetFlags ${SecVS2019BT} ${SF_RO}
    SectionSetText ${SecVS2019BT} ""
  Installed_VS2019BT:

!endif

!ifdef VS2022
  ; detect VS2022
  ClearErrors
  Push 1
  Call DetectVS2022_InstallationFolder
  StrCmp $1 "" 0 Installed_VS2022
    SectionSetFlags ${SecVS2022} ${SF_RO}
    goto Done_VS2022
  Installed_VS2022:
    SectionSetText ${SecVS2022} "Install in $2"
  Done_VS2022:

  ClearErrors
  Push 2
  Call DetectVS2022_InstallationFolder
  StrCmp $1 "" 0 Installed_VS2022_2
    SectionSetFlags ${SecVS2022_2} ${SF_RO}
    SectionSetText ${SecVS2022_2} ""
    goto Done_VS2022_2
  Installed_VS2022_2:
    SectionSetText ${SecVS2022_2} "Install in $2"
  Done_VS2022_2:

  ClearErrors
  Push 3
  Call DetectVS2022_InstallationFolder
  StrCmp $1 "" 0 Installed_VS2022_3
    SectionSetFlags ${SecVS2022_3} ${SF_RO}
    SectionSetText ${SecVS2022_3} ""
    goto Done_VS2022_3
  Installed_VS2022_3:
    SectionSetText ${SecVS2022_3} "Install in $2"
  Done_VS2022_3:

  ClearErrors
  Push 4
  Call DetectVS2022_InstallationFolder
  StrCmp $1 "" 0 Installed_VS2022_4
    SectionSetFlags ${SecVS2022_4} ${SF_RO}
    SectionSetText ${SecVS2022_4} ""
    goto Done_VS2022_4
  Installed_VS2022_4:
    SectionSetText ${SecVS2022_4} "Install in $2"
  Done_VS2022_4:

  ; detect VS2022 Build Tools
  ClearErrors
  Call DetectVS2022BuildTools_InstallationFolder
  StrCmp $1 "" 0 Installed_VS2022BT
    SectionSetFlags ${SecVS2022BT} ${SF_RO}
    SectionSetText ${SecVS2022BT} ""
  Installed_VS2022BT:

!endif

!ifdef VS2026
  ; detect VS2026
  ClearErrors
  Push 1
  Call DetectVS2026_InstallationFolder
  StrCmp $1 "" 0 Installed_VS2026
    SectionSetFlags ${SecVS2026} ${SF_RO}
    goto Done_VS2026
  Installed_VS2026:
    SectionSetText ${SecVS2026} "Install in $2"
  Done_VS2026:
!endif

!ifdef MAGO
  Call DetectVSCodeCPPExtension
  StrCmp $0 "0" 0 Installed_VSCode
    SectionSetFlags ${SecMagoVSCode} ${SF_RO}
  Installed_VSCode:
!endif

!ifdef EXPRESS
  ; detect VCExpress 2008
  ClearErrors
  ReadRegStr $1 ${VS_REGISTRY_ROOT} "${VCEXP2008_REGISTRY_KEY}" InstallDir
  IfErrors 0 Installed_VCExpress2008
    SectionSetFlags ${SecVcExpress2008} ${SF_RO}
    SectionSetText ${SecVcExpress2008} ""
  Installed_VCExpress2008:

  ; detect VCExpress 2010
  ClearErrors
  ReadRegStr $1 ${VS_REGISTRY_ROOT} "${VCEXP2010_REGISTRY_KEY}" InstallDir
  IfErrors 0 Installed_VCExpress2010
    SectionSetFlags ${SecVcExpress2010} ${SF_RO}
    SectionSetText ${SecVcExpress2010} ""
  Installed_VCExpress2010:
!endif

  !insertmacro INSTALLOPTIONS_EXTRACT ${DMD_PAGE_INI}
  
FunctionEnd

;--------------------------------
!macro DownloadAndRun Filename Url AltUrl
  inetc::get /CAPTION "Downloading ${Filename}..." /BANNER "" "${Url}" "$TEMP\${Filename}"
  Pop $0
  StrCmp $0 "OK" run_${Filename}
  !if `${AltUrl}` != ""
    inetc::get /CAPTION "Downloading ${Filename}..." /BANNER "" "${AltUrl}" "$TEMP\${Filename}"
    Pop $0
    StrCmp $0 "OK" run_${Filename}
  !endif

  ; failed
  MessageBox MB_OK|MB_ICONEXCLAMATION "Could not download ${Filename}$\r$\n$\r$\n${Url}" /SD IDOK

  Goto dandr_done_${Filename}

  run_${Filename}:
  DetailPrint "Running ${Filename}"
  ExecWait "$TEMP\${Filename}"

  Delete "$TEMP\${Filename}"

  dandr_done_${Filename}:
!macroend

Function VSInstallPage

  Call DetectVC ; detects older versions of VS (but also build tools)
  StrCmp $VCVersion "" test_vs
    Abort
  test_vs:
  Call DetectVS
  StrCmp $VSVersion "" ask_vs
    Abort
  ask_vs:

  !insertmacro MUI_HEADER_TEXT "Choose Visual Studio Installation" "Choose the Visual Studio version to install"
  !insertmacro INSTALLOPTIONS_EXTRACT "vsinstall.ini"
  !insertmacro INSTALLOPTIONS_DISPLAY "vsinstall.ini"

FunctionEnd

Function ValidateVSInstallPage

  !insertmacro INSTALLOPTIONS_READ $0 "vsinstall.ini" "Field 2" "State"
  StrCmp $0 1 install_vs2022
  !insertmacro INSTALLOPTIONS_READ $0 "vsinstall.ini" "Field 3" "State"
  StrCmp $0 1 install_vs2019
  goto done_vs

  install_vs2022:
    !insertmacro DownloadAndRun ${VS2022Filename} ${VS2022Url} ""
    goto check_vs

  install_vs2019:
    !insertmacro DownloadAndRun ${VS2019Filename} ${VS2019Url} ""
    goto check_vs

  check_vs:
    Call DetectVS
    StrCmp $VSVersion "" 0 done_vs
    Abort

  done_vs:

FunctionEnd

Function VCInstallPage

  Call DetectVC
  StrCmp $VCVersion "" ask_vs
  Abort
  ask_vs:

  !insertmacro MUI_HEADER_TEXT "Visual C++ Installation" "Install the C++ environment in Visual Studio"
  !insertmacro INSTALLOPTIONS_EXTRACT "vcinstall.ini"
  !insertmacro INSTALLOPTIONS_DISPLAY "vcinstall.ini"

FunctionEnd

Function ValidateVCInstallPage

  !insertmacro INSTALLOPTIONS_READ $0 "vcinstall.ini" "Field 2" "State"
  StrCmp $0 1 run_vs_installer
  goto done_vc

  run_vs_installer:
    DetailPrint "Running ${VSINSTALLER}"
    ExecWait "${VSINSTALLER}"
    goto check_vc

  check_vc:
    Call DetectVC
    StrCmp $VVVersion "" 0 done_vc
    Abort

  done_vc:

FunctionEnd

;--------------------------------
Function DMDInstallPage

!ifdef DMD
  !insertmacro MUI_HEADER_TEXT "Compiler Base Folder" "Specify the directory where D compilers are managed"

  ReadRegStr $CompilerInstallDir HKLM "Software\${APPNAME}" "BaseInstallDir" 
  IfErrors CompilerInstallDirEmpty
  StrCmp "$CompilerInstallDir" "" CompilerInstallDirEmpty SkipInstallOptionsPage
  CompilerInstallDirEmpty:
    ReadRegStr $DInstallDir HKLM "SOFTWARE\DMD" "InstallationFolder" 
    IfErrors 0 HasDInstallationFolder
    ReadRegStr $DInstallDir HKLM "SOFTWARE\D" "Install_Dir" 
    IfErrors 0 HasDInstallationFolder
    StrCpy $DInstallDir "C:\D"
  HasDInstallationFolder:
    StrCpy $CompilerInstallDir $DInstallDir
  HasCompilerInstallDir:
  
  WriteINIStr "$PLUGINSDIR\${DMD_PAGE_INI}" "Field 1" "State" $CompilerInstallDir

!else
  !insertmacro MUI_HEADER_TEXT "DMD Installation Folder" "Specify the directory where DMD is installed"

  ReadRegStr $DMDInstallDir HKLM "Software\${APPNAME}" "DMDInstallDir" 
  IfErrors DMDInstallDirEmpty
  StrCmp "$DMDInstallDir" "" DMDInstallDirEmpty SkipInstallOptionsPage
  DMDInstallDirEmpty:
    ReadRegStr $DInstallDir HKLM "SOFTWARE\DMD" "InstallationFolder" 
    IfErrors 0 HasDInstallationFolder
    ReadRegStr $DInstallDir HKLM "SOFTWARE\D" "Install_Dir" 
    IfErrors HasDmdInstallDir
  HasDInstallationFolder:
    StrCpy $DmdInstallDir $DInstallDir\dmd2
  HasDMDInstallDir:
  
  WriteINIStr "$PLUGINSDIR\${DMD_PAGE_INI}" "Field 1" "State" $DMDInstallDir
!endif

  !insertmacro INSTALLOPTIONS_DISPLAY ${DMD_PAGE_INI}
  SkipInstallOptionsPage:

FunctionEnd

Function ValidateDMDInstallPage

!ifdef DMD
  ReadINIStr $CompilerInstallDir "$PLUGINSDIR\${DMD_PAGE_INI}" "Field 1" "State"
  WriteRegStr HKLM "Software\${APPNAME}" "BaseInstallDir" $CompilerInstallDir
!else
  ReadINIStr $DMDInstallDir "$PLUGINSDIR\${DMD_PAGE_INI}" "Field 1" "State"
  WriteRegStr HKLM "Software\${APPNAME}" "DMDInstallDir" $DMDInstallDir
!endif

FunctionEnd

!define AutoExpPath ..\Packages\Debugger\autoexp.dat

Function PatchAutoExp
  Exch $1
  Exch
  Exch $0
  Push $2
  
  SectionGetFlags $0 $2
  IntOp $2 $2 & ${SF_SELECTED}
  IntCmp $2 ${SF_SELECTED} enabled NoInstall

enabled:
  ClearErrors
  ReadRegStr $1 ${VS_REGISTRY_ROOT} "$1" InstallDir
  IfErrors NoInstall

  IfFileExists "$1${AutoExpPath}" +1 NoInstall
    
    # make backup
    CopyFiles /SILENT "$1${AutoExpPath}" "$1${AutoExpPath}.bak"
    
    !insertmacro RemoveFromFile "$1${AutoExpPath}" ";; added to [AutoExpand] for cv2pdb" ";; eo added for cv2pdb" NoBackup
    IfErrors SkipAutoExp
      !insertmacro InsertToFile "$1${AutoExpPath}" "[AutoExpand]" "$INSTDIR\cv2pdb\autoexp.expand" NoBackup
    SkipAutoExp:

    !insertmacro RemoveFromFile "$1${AutoExpPath}" ";; added to [Visualizer] for cv2pdb" ";; eo added for cv2pdb" NoBackup
    IfErrors SkipVisualizer
      !insertmacro InsertToFile "$1${AutoExpPath}" "[Visualizer]" "$INSTDIR\cv2pdb\autoexp.visualizer" NoBackup
    SkipVisualizer:
    
    ;;; ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" VerifyMSObj $1'
    
  NoInstall:

  Pop $2
  Pop $0
  Pop $1
FunctionEnd

Function un.PatchAutoExp
  Exch $1
  
  ClearErrors
  ReadRegStr $1 ${VS_REGISTRY_ROOT} "$1" InstallDir
  IfErrors NoInstallDir

    IfFileExists "$1${AutoExpPath}" +1 NoInstallDir
    # make backup
    CopyFiles /SILENT "$1${AutoExpPath}" "$1${AutoExpPath}.bak"
    
    !insertmacro un.RemoveFromFile "$1${AutoExpPath}" ";; added to [AutoExpand] for cv2pdb" ";; eo added for cv2pdb" NoBackup
    !insertmacro un.RemoveFromFile "$1${AutoExpPath}" ";; added to [Visualizer] for cv2pdb" ";; eo added for cv2pdb" NoBackup
    
  NoInstallDir:

  Pop $1
FunctionEnd

;---------------------------------------
Function RegisterMago
  Exch $1
  Exch
  Exch $0
  Push $2
  
  SectionGetFlags $0 $2
  IntOp $2 $2 & ${SF_SELECTED}
  IntCmp $2 ${SF_SELECTED} enabled NoInstall

  # $1 contains registry root
enabled:
  ClearErrors
  
  WriteRegStr ${VS_REGISTRY_ROOT} "$1\InstalledProducts\Mago" "" "Mago Native Debug Engine"
  WriteRegStr ${VS_REGISTRY_ROOT} "$1\InstalledProducts\Mago" "PID" "${MAGO_VERSION}"
  WriteRegStr ${VS_REGISTRY_ROOT} "$1\InstalledProducts\Mago" "ProductDetails" "${MAGO_ABOUT}"
  
  WriteRegStr ${VS_REGISTRY_ROOT}   "$1\${MAGO_ENGINE_KEY}" "CLSID" "${MAGO_CLSID}" 
  WriteRegStr ${VS_REGISTRY_ROOT}   "$1\${MAGO_ENGINE_KEY}" "Name"  "Mago Native" 
  WriteRegDWORD ${VS_REGISTRY_ROOT} "$1\${MAGO_ENGINE_KEY}" "ENC" 0
  WriteRegDWORD ${VS_REGISTRY_ROOT} "$1\${MAGO_ENGINE_KEY}" "Disassembly" 1
  WriteRegDWORD ${VS_REGISTRY_ROOT} "$1\${MAGO_ENGINE_KEY}" "Exceptions" 1
  WriteRegDWORD ${VS_REGISTRY_ROOT} "$1\${MAGO_ENGINE_KEY}" "AlwaysLoadLocal" 1

  ;------ MagoNatCC
  WriteRegStr ${VS_REGISTRY_ROOT}   "$1\${MAGO_EE_KEY}" "Language" "D" 
  WriteRegStr ${VS_REGISTRY_ROOT}   "$1\${MAGO_EE_KEY}" "Name" "D" 
  ; for "Break When Value Changes" in the Locals/Watch context menu
  WriteRegDWORD ${VS_REGISTRY_ROOT} "$1\${MAGO_EE_KEY}" "BreakWhenValueChanges" 1
  ; enable conditional breakpoints
  WriteRegStr ${VS_REGISTRY_ROOT}   "$1\${MAGO_EE_KEY}\Engine" "0" "{449EC4CC-30D2-4032-9256-EE18EB41B62B}"
  WriteRegStr ${VS_REGISTRY_ROOT}   "$1\${MAGO_EE_KEY}\Engine" "1" "{92EF0900-2251-11D2-B72E-0000F87572EF}"

  WriteRegStr ${VS_REGISTRY_ROOT}   "$1\Debugger\CodeView Compilers\68:*" "LanguageID" "${LANGUAGE_CLSID}"
  WriteRegStr ${VS_REGISTRY_ROOT}   "$1\Debugger\CodeView Compilers\68:*" "VendorID"   "${VENDOR_CLSID}"

  ;------ Exceptions
  ${RegisterException} $1 "D Exceptions"
  ${RegisterException} $1 "D Exceptions\core.exception.AssertError"
  ${RegisterException} $1 "D Exceptions\core.exception.FinalizeError"
  ${RegisterException} $1 "D Exceptions\core.exception.HiddenFuncError"
  ${RegisterException} $1 "D Exceptions\core.exception.OutOfMemoryError"
  ${RegisterException} $1 "D Exceptions\core.exception.RangeError"
  ${RegisterException} $1 "D Exceptions\core.exception.SwitchError"
  ${RegisterException} $1 "D Exceptions\core.exception.UnicodeException"
  ${RegisterException} $1 "D Exceptions\core.sync.exception.SyncException"
  ${RegisterException} $1 "D Exceptions\core.thread.FiberException"
  ${RegisterException} $1 "D Exceptions\core.thread.ThreadException"
  ${RegisterException} $1 "D Exceptions\object.Error"
  ${RegisterException} $1 "D Exceptions\object.Exception"
  ${RegisterException} $1 "D Exceptions\std.base64.Base64CharException"
  ${RegisterException} $1 "D Exceptions\std.base64.Base64Exception"
  ${RegisterException} $1 "D Exceptions\std.boxer.UnboxException"
  ${RegisterException} $1 "D Exceptions\std.concurrency.LinkTerminated"
  ${RegisterException} $1 "D Exceptions\std.concurrency.MailboxFull"
  ${RegisterException} $1 "D Exceptions\std.concurrency.MessageMismatch"
  ${RegisterException} $1 "D Exceptions\std.concurrency.OwnerTerminated"
  ${RegisterException} $1 "D Exceptions\std.conv.ConvError"
  ${RegisterException} $1 "D Exceptions\std.conv.ConvOverflowError"
  ${RegisterException} $1 "D Exceptions\std.dateparse.DateParseError"
  ${RegisterException} $1 "D Exceptions\std.demangle.MangleException"
  ${RegisterException} $1 "D Exceptions\std.encoding.EncodingException"
  ${RegisterException} $1 "D Exceptions\std.encoding.UnrecognizedEncodingException"
  ${RegisterException} $1 "D Exceptions\std.exception.ErrnoException"
  ${RegisterException} $1 "D Exceptions\std.file.FileException"
  ${RegisterException} $1 "D Exceptions\std.format.FormatError"
  ${RegisterException} $1 "D Exceptions\std.json.JSONException"
  ${RegisterException} $1 "D Exceptions\std.loader.ExeModuleException"
  ${RegisterException} $1 "D Exceptions\std.math.NotImplemented"
  ${RegisterException} $1 "D Exceptions\std.regexp.RegExpException"
  ${RegisterException} $1 "D Exceptions\std.socket.AddressException"
  ${RegisterException} $1 "D Exceptions\std.socket.HostException"
  ${RegisterException} $1 "D Exceptions\std.socket.SocketAcceptException"
  ${RegisterException} $1 "D Exceptions\std.socket.SocketException"
  ${RegisterException} $1 "D Exceptions\std.stdio.StdioException"
  ${RegisterException} $1 "D Exceptions\std.stream.OpenException"
  ${RegisterException} $1 "D Exceptions\std.stream.ReadException"
  ${RegisterException} $1 "D Exceptions\std.stream.SeekException"
  ${RegisterException} $1 "D Exceptions\std.stream.StreamException"
  ${RegisterException} $1 "D Exceptions\std.stream.StreamFileException"
  ${RegisterException} $1 "D Exceptions\std.stream.WriteException"
  ${RegisterException} $1 "D Exceptions\std.typecons.NotImplementedError"
  ${RegisterException} $1 "D Exceptions\std.uri.URIerror"
  ${RegisterException} $1 "D Exceptions\std.utf.UtfError"
  ${RegisterException} $1 "D Exceptions\std.utf.UtfException"
  ${RegisterException} $1 "D Exceptions\std.variant.VariantException"
  ${RegisterException} $1 "D Exceptions\std.windows.registry.RegistryException"
  ${RegisterException} $1 "D Exceptions\std.windows.registry.Win32Exception"
  ${RegisterException} $1 "D Exceptions\std.xml.CDataException"
  ${RegisterException} $1 "D Exceptions\std.xml.CheckException"
  ${RegisterException} $1 "D Exceptions\std.xml.CommentException"
  ${RegisterException} $1 "D Exceptions\std.xml.DecodeException"
  ${RegisterException} $1 "D Exceptions\std.xml.InvalidTypeException"
  ${RegisterException} $1 "D Exceptions\std.xml.PIException"
  ${RegisterException} $1 "D Exceptions\std.xml.TagException"
  ${RegisterException} $1 "D Exceptions\std.xml.TextException"
  ${RegisterException} $1 "D Exceptions\std.xml.XIException"
  ${RegisterException} $1 "D Exceptions\std.xml.XMLException"
  ${RegisterException} $1 "D Exceptions\std.zip.ZipException"
  ${RegisterException} $1 "D Exceptions\std.zlib.ZlibException"
    
NoInstall:

  Pop $2
  Pop $0
  Pop $1
FunctionEnd

Function un.RegisterMago
  Exch $1

  DeleteRegKey ${VS_REGISTRY_ROOT}   "$1\InstalledProducts\Mago"
  DeleteRegKey ${VS_REGISTRY_ROOT}   "$1\${MAGO_ENGINE_KEY}"
  DeleteRegKey ${VS_REGISTRY_ROOT}   "$1\${MAGO_EXCEPTION_KEY}"
  DeleteRegKey ${VS_REGISTRY_ROOT}   "$1\${MAGO_EE_KEY}"
  DeleteRegKey ${VS_REGISTRY_ROOT}   "$1\Debugger\CodeView Compilers\68:*"

  Pop $1
FunctionEnd

;---------------------------------------
!define VDSERVER_REG_ROOT                   HKCR
!define VDSERVER_FACTORY_NAME               visuald.vdserver.factory
!define VDSERVER_FACTORY_CLSID              {002a2de9-8bb6-484d-9902-7e4ad4084715}
!define VDSERVER_TYPELIB_CLSID              {002a2de9-8bb6-484d-9903-7e4ad4084715}
!define VDSERVER_INTERFACE_NAME             IVDServer
!define VDSERVER_INTERFACE_CLSID            {002a2de9-8bb6-484d-9901-7e4ad4084715}

Function RegisterIVDServer

  WriteRegStr ${VDSERVER_REG_ROOT} "TypeLib\${VDSERVER_TYPELIB_CLSID}\1.0\0\win32" "" $INSTDIR\vdserver.tlb
  WriteRegStr ${VDSERVER_REG_ROOT} "Interface\${VDSERVER_INTERFACE_CLSID}"         "" ${VDSERVER_INTERFACE_NAME}
  WriteRegStr ${VDSERVER_REG_ROOT} "Interface\${VDSERVER_INTERFACE_CLSID}\ProxyStubClsid32" "" {00020424-0000-0000-C000-000000000046}
  WriteRegStr ${VDSERVER_REG_ROOT} "Interface\${VDSERVER_INTERFACE_CLSID}\TypeLib" "" ${VDSERVER_TYPELIB_CLSID}

FunctionEnd

Function un.RegisterIVDServer

  DeleteRegKey ${VDSERVER_REG_ROOT} "TypeLib\${VDSERVER_TYPELIB_CLSID}" 
  DeleteRegKey ${VDSERVER_REG_ROOT} "Interface\${VDSERVER_INTERFACE_CLSID}" 

FunctionEnd

Function RegisterVDServer

  WriteRegStr ${VDSERVER_REG_ROOT} "${VDSERVER_FACTORY_NAME}\CLSID"                "" ${VDSERVER_FACTORY_CLSID}
  WriteRegStr ${VDSERVER_REG_ROOT} "CLSID\${VDSERVER_FACTORY_CLSID}\LocalServer32" "" $INSTDIR\vdserver.exe
  WriteRegStr ${VDSERVER_REG_ROOT} "CLSID\${VDSERVER_FACTORY_CLSID}\TypeLib"       "" ${VDSERVER_TYPELIB_CLSID}

FunctionEnd

Function un.RegisterVDServer

  DeleteRegKey ${VDSERVER_REG_ROOT} "${VDSERVER_FACTORY_NAME}" 
  DeleteRegKey ${VDSERVER_REG_ROOT} "CLSID\${VDSERVER_FACTORY_CLSID}"

FunctionEnd

;---------------------------------------
!define DMDSERVER_REG_ROOT                  HKCR
!define DMDSERVER_FACTORY_NAME              visuald.dmdserver.factory
!define DMDSERVER_FACTORY_CLSID             {002a2de9-8bb6-484d-9906-7e4ad4084715}
; typelib and IVDServer interface inherited from vdserver.exe

Function RegisterDMDServer

  WriteRegStr ${DMDSERVER_REG_ROOT} "${DMDSERVER_FACTORY_NAME}\CLSID"                "" ${DMDSERVER_FACTORY_CLSID}
  WriteRegStr ${DMDSERVER_REG_ROOT} "CLSID\${DMDSERVER_FACTORY_CLSID}\LocalServer32" "" $INSTDIR\dmdserver.exe
  WriteRegStr ${DMDSERVER_REG_ROOT} "CLSID\${DMDSERVER_FACTORY_CLSID}\ProgId"        "" DMDServer.VDServer
  WriteRegStr ${DMDSERVER_REG_ROOT} "CLSID\${DMDSERVER_FACTORY_CLSID}\Implemented Categories\{62C8FE65-4EBB-45e7-B440-6E39B2CDBF29}" "" ""

  SetRegView 64
  WriteRegStr   HKLM "SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps\dmdserver.exe" "DumpFolder" "%LOCALAPPDATA%\CrashDumps"
  WriteRegDWORD HKLM "SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps\dmdserver.exe" "DumpCount"  10
  SetRegView 32

FunctionEnd

Function un.RegisterDMDServer

  DeleteRegKey ${DMDSERVER_REG_ROOT} "${DMDSERVER_FACTORY_NAME}" 
  DeleteRegKey ${DMDSERVER_REG_ROOT} "CLSID\${DMDSERVER_FACTORY_CLSID}"

FunctionEnd

;---------------------------------------
!define DPARSER_REG_ROOT                   HKCR
!define DPARSER_FACTORY_NAME               DParserCOMServer.VDServerClassFactory
!define DPARSER_FACTORY_CLSID              {002a2de9-8bb6-484d-aa05-7e4ad4084715}
!define DPARSER_VDSERVER_CLSID             {002a2de9-8bb6-484d-aa05-7e4ad4084715}
; typelib and IVDServer interface inherited from vdserver.exe

Function RegisterDParser

  WriteRegStr ${DPARSER_REG_ROOT} "${DPARSER_FACTORY_NAME}\CLSID"                "" ${DPARSER_FACTORY_CLSID}
  WriteRegStr ${DPARSER_REG_ROOT} "CLSID\${DPARSER_FACTORY_CLSID}\LocalServer32" "" $INSTDIR\DParser\DParserCOMServer.exe
  WriteRegStr ${DPARSER_REG_ROOT} "CLSID\${DPARSER_FACTORY_CLSID}\ProgId"        "" DParserCOMServer.VDServer
  WriteRegStr ${DPARSER_REG_ROOT} "CLSID\${DPARSER_FACTORY_CLSID}\Implemented Categories\{62C8FE65-4EBB-45e7-B440-6E39B2CDBF29}" "" ""

;  WriteRegStr ${DPARSER_REG_ROOT} "${DPARSER_FACTORY_NAME}\CLSID"                 "" ${DPARSER_VDSERVER_CLSID}
;  WriteRegStr ${DPARSER_REG_ROOT} "CLSID\${DPARSER_VDSERVER_CLSID}\LocalServer32" "" $INSTDIR\DParser\DParserCOMServer.exe
;  WriteRegStr ${DPARSER_REG_ROOT} "CLSID\${DPARSER_VDSERVER_CLSID}\ProgId"        "" DParserCOMServer.VDServer
;  WriteRegStr ${DPARSER_REG_ROOT} "CLSID\${DPARSER_VDSERVER_CLSID}\Implemented Categories\{62C8FE65-4EBB-45e7-B440-6E39B2CDBF29}" "" ""

FunctionEnd

Function un.RegisterDParser

  DeleteRegKey ${DPARSER_REG_ROOT} "${DPARSER_FACTORY_NAME}" 
  DeleteRegKey ${DPARSER_REG_ROOT} "CLSID\${DPARSER_FACTORY_CLSID}"

FunctionEnd

;---------------------------------------
Function VSConfigurationChanged
  Exch $1 ; argument "${VS2017_INSTALL_KEY}Common7\IDE" 

  IfErrors NoVS2017
    StrCpy $1 "$1\Extensions\extensions.configurationchanged"
    FileOpen $2 $1 "w"              ; create file
    IfErrors NoVS2017
    FileClose $R1                   ; empty file good enough
  NoVS2017:
  Pop $1
FunctionEnd

Function un.VSConfigurationChanged
  Exch $1 ; argument "${VS2017_INSTALL_KEY}Common7\IDE" 

  StrCpy $1 "$1\Extensions\extensions.configurationchanged"
  FileOpen $2 $1 "w"              ; create file
  IfErrors NoVS2017
    FileClose $R1                   ; empty file good enough
  NoVS2017:
  Pop $1
FunctionEnd

Function DetectVS2017BuildTools_InstallationFolder

  StrCpy $0 0
  loop:
    EnumRegKey $1 HKLM SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall $0
    StrCmp $1 "" done
    ReadRegStr $2 HKLM SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\$1 DisplayName
    IfErrors NoDisplayName
        StrCmp $2 "Visual Studio Build Tools 2017" 0 NotVS2017BT
            ReadRegStr $2 HKLM SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\$1 InstallLocation
            IfErrors NoInstallLocation
                ; MessageBox MB_YESNO|MB_ICONQUESTION "$2$\n$\nMore?" IDYES 0 IDNO done
                StrCpy $1 "$2\\"
                return
            NoInstallLocation:
        NotVS2017BT:
    NoDisplayName:
    IntOp $0 $0 + 1
    Goto loop
  done:
  StrCpy $1 ""

FunctionEnd

!ifdef VS2019
Function DetectVS2019_InstallationFolder

  StrCpy $0 0
  loop:
    EnumRegKey $1 HKLM SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall $0
    ; MessageBox MB_YESNO|MB_ICONQUESTION "Enum: $1$\n$\nMore?" IDYES 0 IDNO done
    StrCmp $1 "" done
    ReadRegStr $2 HKLM SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\$1 DisplayName
    IfErrors NoDisplayName
        ; MessageBox MB_YESNO|MB_ICONQUESTION "Displayname: $2$\n$\nMore?" IDYES 0 IDNO done
        StrCpy $3 $2 14
        ; MessageBox MB_YESNO|MB_ICONQUESTION "Visual Studio in: '$3'$\n$\nMore?" IDYES 0 IDNO done
        StrCmp $3 "Visual Studio " 0 NotVS2019
        StrCpy $3 $2 12 -12
        ; MessageBox MB_YESNO|MB_ICONQUESTION "2019 Preview in: '$3'$\n$\nMore?" IDYES 0 IDNO done
        StrCmp $3 "2019 Preview" IsVS2019
        StrCpy $3 $2 4 -4
        ; MessageBox MB_YESNO|MB_ICONQUESTION "2019 in: '$3'$\n$\nMore?" IDYES 0 IDNO done
        StrCmp $3 "2019" IsVS2019 NotVS2019
        IsVS2019:
            ReadRegStr $2 HKLM SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\$1 InstallLocation
            IfErrors NoInstallLocation
                ; MessageBox MB_YESNO|MB_ICONQUESTION "$2$\n$\nMore?" IDYES 0 IDNO done
                StrCpy $1 "$2\\"
                return
            NoInstallLocation:
        NotVS2019:
    NoDisplayName:
    IntOp $0 $0 + 1
    Goto loop
  done:
  StrCpy $1 ""

FunctionEnd

Function DetectVS2019BuildTools_InstallationFolder

  StrCpy $0 0
  loop:
    EnumRegKey $1 HKLM SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall $0
    StrCmp $1 "" done
    ReadRegStr $2 HKLM SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\$1 DisplayName
    IfErrors NoDisplayName
        StrCmp $2 "Visual Studio Build Tools 2019" 0 NotVS2019BT
            ReadRegStr $2 HKLM SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\$1 InstallLocation
            IfErrors NoInstallLocation
                ; MessageBox MB_YESNO|MB_ICONQUESTION "$2$\n$\nMore?" IDYES 0 IDNO done
                StrCpy $1 "$2\\"
                return
            NoInstallLocation:
        NotVS2019BT:
    NoDisplayName:
    IntOp $0 $0 + 1
    Goto loop
  done:
  StrCpy $1 ""

FunctionEnd
!endif

!ifdef VS2022
; expects index of installation to be pushed as an argument, return folder in $1, display name in $2
Function DetectVS2022_InstallationFolder
  Exch $4

  StrCpy $0 0
  loop:
    EnumRegKey $1 HKLM SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall $0
    ; MessageBox MB_YESNO|MB_ICONQUESTION "Enum: $1$\n$\nMore?" IDYES 0 IDNO done
    StrCmp $1 "" done
    ReadRegStr $2 HKLM SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\$1 DisplayName
    IfErrors NoDisplayName
        ; MessageBox MB_YESNO|MB_ICONQUESTION "Displayname: $2$\n$\nMore?" IDYES 0 IDNO done
        StrCpy $3 $2 14
        ; MessageBox MB_YESNO|MB_ICONQUESTION "Visual Studio in: '$3'$\n$\nMore?" IDYES 0 IDNO done
        StrCmp $3 "Visual Studio " 0 NotVS2022
        ${StrCount} $2 "2022"
        Pop $3
        ; MessageBox MB_YESNO|MB_ICONQUESTION "2022 count '$3'$\n$\nMore?" IDYES 0 IDNO done
        IntCmp $3 0 NotVS2022 NotVS2022 0
            ReadRegStr $3 HKLM SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\$1 InstallLocation
            IfErrors NoInstallLocation
                ; MessageBox MB_YESNO|MB_ICONQUESTION "$3$\n$\nMore?" IDYES 0 IDNO done
                IntOp $4 $4 - 1
                IntCmp $4 0 idxZero idxNotZero idxNotZero
                idxZero:
                    StrCpy $1 "$3\\"
                    Pop $4
                    return
                idxNotZero:
            NoInstallLocation:
        NotVS2022:
    NoDisplayName:
    IntOp $0 $0 + 1
    Goto loop
  done:
  StrCpy $1 ""
  Pop $4

FunctionEnd

Function DetectVS2022BuildTools_InstallationFolder

  StrCpy $0 0
  loop:
    EnumRegKey $1 HKLM SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall $0
    StrCmp $1 "" done
    ReadRegStr $2 HKLM SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\$1 DisplayName
    IfErrors NoDisplayName
        StrCmp $2 "Visual Studio Build Tools 2022" 0 NotVS2022BT
            ReadRegStr $2 HKLM SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\$1 InstallLocation
            IfErrors NoInstallLocation
                ; MessageBox MB_YESNO|MB_ICONQUESTION "$2$\n$\nMore?" IDYES 0 IDNO done
                StrCpy $1 "$2\\"
                return
            NoInstallLocation:
        NotVS2022BT:
    NoDisplayName:
    IntOp $0 $0 + 1
    Goto loop
  done:
  StrCpy $1 ""

FunctionEnd

Function InstallForVS2022

  Exch $1 ; argument Index

  ;ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" RunDLLRegister ${VS2022_REGISTRY_KEY}'
  ;WriteRegStr ${VS_REGISTRY_ROOT} "${VS2022_REGISTRY_KEY}${VDSETTINGS_KEY}" "DMDInstallDir" $DMDInstallDir
  ;${RegisterWin32Exception} ${VS2022_REGISTRY_KEY} "Win32 Exceptions\D Exception"

  Push $1
  Call DetectVS2022_InstallationFolder
  WriteRegStr HKLM "Software\${APPNAME}" "VS2022InstallDir" $1

  StrCpy $1 "$1Common7\IDE\"
  RMDir /r '$1${EXTENSION_DIR_APP}'
  ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" WritePackageDef ${VS2022_REGISTRY_KEY} $1${EXTENSION_DIR}\visuald.pkgdef'
  ${AddItem} "$1${EXTENSION_DIR}\visuald.pkgdef"

  ${SetOutPath} "$1${EXTENSION_DIR}"
  ${File} ..\nsis\Extensions_vs17\ extension.vsixmanifest
  ${File} ..\nsis\Extensions\ vdlogo.ico
  ${CopyMefExtensions17}
  ${AddItem} "$1${EXTENSION_DIR}"

  GetFullPathName $0 $INSTDIR
  !insertmacro ReplaceInFile "$1${EXTENSION_DIR}\extension.vsixmanifest" "VDINSTALLPATH" "$0" NoBackup
  !insertmacro ReplaceInFile "$1${EXTENSION_DIR}\extension.vsixmanifest" "VSVERSION" "17" NoBackup
  !insertmacro ReplaceInFile "$1${EXTENSION_DIR}\extension.vsixmanifest" "VDVERSION" "${VERSION_MAJOR}.${VERSION_MINOR}" NoBackup

  !ifdef MAGO
    ; remove old DLL, now in x64\
    Delete "$1..\Packages\Debugger\MagoNatCC.dll"
    ${SetOutPath} "$1..\Packages\Debugger\x64"
    ${File} ${MAGO_SOURCE}\bin\x64\Release\ MagoNatCC.dll
    ${SetOutPath} "$1..\Packages\Debugger\arm64"
    ${File} ${MAGO_SOURCE}\bin\ARM64\Release\ MagoNatCC.dll
    ${SetOutPath} "$1..\Packages\Debugger"
    ${File} ${MAGO_SOURCE}\bin\x64\Release\ MagoNatCC.vsdconfig
  !endif

  ${SetOutPath} "$1\PublicAssemblies"
  ${File} "..\bin\Release\VisualDWizard\obj\" VisualDWizard.dll

  push $1
  Call VSConfigurationChanged

  pop $1

FunctionEnd

!endif ; VS2022

!ifdef VS2026
; TODO: expects index of installation to be pushed as an argument, return folder in $1, display name in $2
Function DetectVS2026_InstallationFolder

    StrCpy $3 "$PROGRAMFILES\Microsoft Visual Studio\Installer\vswhere.exe"
    IfFileExists "$3" 0 no_vswhere
        nsExec::ExecToStack '"$3" -products * -prerelease  -version [18.0,19.0) -property displayName'
        Pop $0 ; result code
        Pop $2 ; stdout: name
        StrCmp $0 0 0 no_vswhere
        StrCmp $2 "" no_vswhere

        nsExec::ExecToStack '"$3" -products * -prerelease  -version [18.0,19.0) -property installationPath'
        Pop $0 ; result code
        Pop $1 ; stdout: path
        StrCmp $0 0 0 no_vswhere
        StrCmp $1 "" no_vswhere
        ; return path in $1 with trailing separator
        ${StrTrimNewLines} $0 "$0"
        ${StrTrimNewLines} $1 "$1"
        StrCpy $1 "$1\"
        Goto done
    no_vswhere:
    StrCpy $1 ""
    StrCpy $2 ""
    done:

FunctionEnd

Function InstallForVS2026

  Exch $1 ; argument Index

  Push $1
  Call DetectVS2026_InstallationFolder
  WriteRegStr HKLM "Software\${APPNAME}" "VS2026InstallDir" $1

  StrCpy $1 "$1Common7\IDE\"
  RMDir /r '$1${EXTENSION_DIR_APP}'
  ExecWait '$SYSDIR\rundll32 "$INSTDIR\${DLLNAME}" WritePackageDef ${VS2026_REGISTRY_KEY} $1${EXTENSION_DIR}\visuald.pkgdef'
  ${AddItem} "$1${EXTENSION_DIR}\visuald.pkgdef"

  ${SetOutPath} "$1${EXTENSION_DIR}"
  ${File} ..\nsis\Extensions_vs17\ extension.vsixmanifest
  ${File} ..\nsis\Extensions\ vdlogo.ico
  ${CopyMefExtensions17}
  ${AddItem} "$1${EXTENSION_DIR}"

  GetFullPathName $0 $INSTDIR
  !insertmacro ReplaceInFile "$1${EXTENSION_DIR}\extension.vsixmanifest" "VDINSTALLPATH" "$0" NoBackup
  !insertmacro ReplaceInFile "$1${EXTENSION_DIR}\extension.vsixmanifest" "VSVERSION" "18" NoBackup
  !insertmacro ReplaceInFile "$1${EXTENSION_DIR}\extension.vsixmanifest" "VDVERSION" "${VERSION_MAJOR}.${VERSION_MINOR}" NoBackup

  !ifdef MAGO
    ; remove old DLL, now in x64\
    Delete "$1..\Packages\Debugger\MagoNatCC.dll"
    ${SetOutPath} "$1..\Packages\Debugger\x64"
    ${File} ${MAGO_SOURCE}\bin\x64\Release\ MagoNatCC.dll
    ${SetOutPath} "$1..\Packages\Debugger\arm64"
    ${File} ${MAGO_SOURCE}\bin\ARM64\Release\ MagoNatCC.dll
    ${SetOutPath} "$1..\Packages\Debugger"
    ${File} ${MAGO_SOURCE}\bin\x64\Release\ MagoNatCC.vsdconfig
  !endif

  ${SetOutPath} "$1\PublicAssemblies"
  ${File} "..\bin\Release\VisualDWizard\obj\" VisualDWizard.dll

  push $1
  Call VSConfigurationChanged

  pop $1

FunctionEnd

!endif ; VS2026

; -----------------------------------------

Function DetectVS
    ClearErrors

    StrCpy $VSVersion ""
    StrCpy $0 "$PROGRAMFILES\Microsoft Visual Studio\Installer\vswhere.exe"
    IfFileExists "$0" 0 no_vswhere
        nsExec::ExecToStack '"$0" -products * -prerelease -property installationPath'
        Pop $0 ; result code
        Pop $1 ; stdout: path
        StrCmp $0 0 0 no_vswhere
        StrCmp $1 "" no_vswhere
        StrCpy $VSVersion "VS2017+" ; value not used, but only checked if empty
    no_vswhere:

FunctionEnd

Function DetectVC
    ClearErrors

    StrCpy $0 "$PROGRAMFILES\Microsoft Visual Studio\Installer\vswhere.exe"
    IfFileExists "$0" 0 no_vswhere
        nsExec::ExecToStack '"$0" -products * -prerelease -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath'
        Pop $0 ; result code
        Pop $1 ; stdout: path
        StrCmp $0 0 0 no_vswhere
        StrCmp $1 "" no_vswhere
        StrCpy $VCVersion "VC2017+" ; value not used, but only checked if empty
        StrCpy $VCPath $1
        Goto done
    no_vswhere:

    Call DetectVS2019_InstallationFolder
    StrCpy $1 "VC2019"
    StrCmp $0 "" not_vc2019 vs2019
    vs2019:
        ${LineRead} "$0\VC\Auxiliary\Build\Microsoft.VCToolsVersion.default.txt" "1" $2
        IfErrors not_vc2019
        StrCpy $0 "$0\VC\Tools\MSVC\$2"
        Goto done_vs
    not_vc2019:

    Call DetectVS2019BuildTools_InstallationFolder
    StrCpy $1 "VC2019BT"
    StrCmp $0 "" not_vc2019BT vs2019BT
    vs2019BT:
        ${LineRead} "$0\VC\Auxiliary\Build\Microsoft.VCToolsVersion.default.txt" "1" $2
        IfErrors not_vc2019BT
        StrCpy $0 "$0\VC\Tools\MSVC\$2"
        Goto done_vs
    not_vc2019BT:

    ReadRegStr $0 HKLM "SOFTWARE\Microsoft\VisualStudio\SxS\VS7" "15.0"
    StrCpy $1 "VC2017"
    IfErrors not_vc2017
        ${LineRead} "$0\VC\Auxiliary\Build\Microsoft.VCToolsVersion.default.txt" "1" $2
        IfErrors not_vc2017
        StrCpy $0 "$0\VC\Tools\MSVC\$2"
        Goto done_vs
    not_vc2017:

    Call DetectVS2017BuildTools_InstallationFolder
    StrCpy $1 "VC2017BT"
    StrCmp $0 "" not_vc2017BT vs2017BT
    vs2017BT:
        ${LineRead} "$0\VC\Auxiliary\Build\Microsoft.VCToolsVersion.default.txt" "1" $2
        IfErrors not_vc2017BT
        StrCpy $0 "$0\VC\Tools\MSVC\$2"
        Goto done_vs
    not_vc2017BT:

    ClearErrors
    ReadRegStr $0 HKLM "Software\Microsoft\VisualStudio\14.0\Setup\VC" "ProductDir"
    StrCpy $1 "VC2015"
    IfErrors 0 done_vs
    ClearErrors
    ReadRegStr $0 HKLM "Software\Microsoft\VisualStudio\12.0\Setup\VC" "ProductDir"
    StrCpy $1 "VC2013"
    IfErrors 0 done_vs
    ClearErrors
    ReadRegStr $0 HKLM "Software\Microsoft\VisualStudio\11.0\Setup\VC" "ProductDir"
    StrCpy $1 "VC2012"
    IfErrors 0 done_vs
    ClearErrors
    ReadRegStr $0 HKLM "Software\Microsoft\VisualStudio\10.0\Setup\VC" "ProductDir"
    StrCpy $1 "VC2010"
    IfErrors 0 done_vs
    ClearErrors
    ReadRegStr $0 HKLM "Software\Microsoft\VisualStudio\9.0\Setup\VC" "ProductDir"
    StrCpy $1 "VC2008"
    IfErrors done done_vs

    done_vs:
    StrCpy $VCPath $0
    StrCpy $VCVersion $1
    done:

FunctionEnd

Function DetectVSCodeCPPExtension
    Push $1
    Push $2

    ; VS Code extensions directory
    StrCpy $1 "$PROFILE\.vscode\extensions"

    ; Default return value = 0 (not found)
    StrCpy $0 "0"

    ; Check if directory exists
    IfFileExists "$1\*.*" 0 done

    FindFirst $2 $R0 "$1\ms-vscode.cpptools*"
    ${If} $2 == ""
        ; Nothing found yet
    ${Else}
        ; Found at least one extension
        StrCpy $0 "1"
        FindClose $2
        Goto done
    ${EndIf}

done:
    Pop $2
    Pop $1
    ; Return value in $0
FunctionEnd
