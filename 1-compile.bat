@echo off
setlocal EnableExtensions EnableDelayedExpansion

set "ROOT=%~dp0"
set "BIN=%ROOT%bin"
set "BUILD=%BIN%\build"
set "MIN_JAVA_MAJOR=8"

call :check_jdk_for_compile
if errorlevel 1 exit /b 1

call :check_dependencies
if errorlevel 1 exit /b 1

if not exist "%BIN%" mkdir "%BIN%"
if not exist "%BUILD%" mkdir "%BUILD%"

del /q "%BIN%\BpDemoServer.jar" >nul 2>nul
del /q "%BIN%\BpDemoClient.jar" >nul 2>nul
del /q "%BUILD%\BpDemo*.class" >nul 2>nul
del /q "%BUILD%\MANIFEST_*.MF" >nul 2>nul

javac -encoding UTF-8 -cp "%ROOT%lib\*" -d "%BUILD%" "%ROOT%BpDemoServer.java" "%ROOT%BpDemoClient.java"
if errorlevel 1 goto :fail

(
echo Manifest-Version: 1.0
echo Main-Class: BpDemoServer
echo Class-Path: ../lib/netty-common-4.1.100.Final.jar ../lib/netty-buffer-4.1.100.Final.jar ../lib/netty-transport-4.1.100.Final.jar ../lib/netty-resolver-4.1.100.Final.jar
echo.
) > "%BUILD%\MANIFEST_SERVER.MF"

(
echo Manifest-Version: 1.0
echo Main-Class: BpDemoClient
echo Class-Path: ../lib/netty-common-4.1.100.Final.jar ../lib/netty-buffer-4.1.100.Final.jar ../lib/netty-transport-4.1.100.Final.jar ../lib/netty-resolver-4.1.100.Final.jar
echo.
) > "%BUILD%\MANIFEST_CLIENT.MF"

pushd "%BUILD%"
jar cfm "%BIN%\BpDemoServer.jar" "%BUILD%\MANIFEST_SERVER.MF" BpDemoServer*.class
if errorlevel 1 (
  popd
  goto :fail
)
jar cfm "%BIN%\BpDemoClient.jar" "%BUILD%\MANIFEST_CLIENT.MF" BpDemoClient*.class
if errorlevel 1 (
  popd
  goto :fail
)
popd

echo [OK] built jars:
echo   %BIN%\BpDemoServer.jar
echo   %BIN%\BpDemoClient.jar
exit /b 0

:fail
echo [ERROR] build failed.
exit /b 1

:check_jdk_for_compile
call :require_cmd java
if errorlevel 1 exit /b 1
call :require_cmd javac
if errorlevel 1 exit /b 1
call :require_cmd jar
if errorlevel 1 exit /b 1
call :check_java_version
if errorlevel 1 exit /b 1
exit /b 0

:check_dependencies
call :check_dep "netty-common-4.1.100.Final.jar" "660474"
if errorlevel 1 exit /b 1
call :check_dep "netty-buffer-4.1.100.Final.jar" "306739"
if errorlevel 1 exit /b 1
call :check_dep "netty-transport-4.1.100.Final.jar" "489999"
if errorlevel 1 exit /b 1
call :check_dep "netty-resolver-4.1.100.Final.jar" "37795"
if errorlevel 1 exit /b 1
exit /b 0

:check_dep
set "DEP_FILE=%~1"
set "DEP_SIZE=%~2"
set "DEP_PATH=%ROOT%lib\%DEP_FILE%"
if not exist "%DEP_PATH%" (
  echo [ERROR] Missing dependency: %DEP_PATH%
  echo [HINT] Run: 0-setup-deps.bat
  exit /b 1
)
for %%I in ("%DEP_PATH%") do set "ACTUAL_SIZE=%%~zI"
if not "!ACTUAL_SIZE!"=="%DEP_SIZE%" (
  echo [ERROR] Dependency size mismatch: %DEP_PATH%
  echo         expected=%DEP_SIZE% actual=!ACTUAL_SIZE!
  echo [HINT] Run: 0-setup-deps.bat
  exit /b 1
)
exit /b 0

:require_cmd
where %~1 >nul 2>nul
if errorlevel 1 (
  echo [ERROR] Missing command: %~1
  call :print_java_help
  exit /b 1
)
exit /b 0

:check_java_version
set "JAVA_VER_LINE="
for /f "tokens=*" %%L in ('java -version 2^>^&1 ^| findstr /i "version"') do (
  if not defined JAVA_VER_LINE set "JAVA_VER_LINE=%%L"
)
if not defined JAVA_VER_LINE (
  echo [ERROR] Unable to parse Java version from java -version.
  call :print_java_help
  exit /b 1
)

set "JAVA_VER="
for /f "tokens=2 delims=\"" %%V in ("!JAVA_VER_LINE!") do set "JAVA_VER=%%V"
if not defined JAVA_VER (
  echo [ERROR] Unable to parse Java version string.
  call :print_java_help
  exit /b 1
)

set "JAVA_MAJOR="
for /f "tokens=1,2 delims=." %%A in ("!JAVA_VER!") do (
  if "%%A"=="1" (
    set "JAVA_MAJOR=%%B"
  ) else (
    set "JAVA_MAJOR=%%A"
  )
)
for /f "delims=0123456789" %%X in ("!JAVA_MAJOR!") do set "JAVA_MAJOR="
if not defined JAVA_MAJOR (
  echo [ERROR] Unsupported Java version: !JAVA_VER!
  call :print_java_help
  exit /b 1
)
if !JAVA_MAJOR! LSS %MIN_JAVA_MAJOR% (
  echo [ERROR] Java !JAVA_MAJOR! is too old. Need Java %MIN_JAVA_MAJOR%^+.
  call :print_java_help
  exit /b 1
)
exit /b 0

:print_java_help
echo [HINT] Please install Azul Zulu JDK/JRE (recommended 17 LTS):
echo        https://www.azul.com/downloads/?package=jdk
echo        https://www.azul.com/downloads/?package=jre
echo        Then reopen cmd/terminal and verify:
echo          java -version
echo          javac -version
echo          jar --version
exit /b 0
