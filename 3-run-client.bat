@echo off
setlocal EnableExtensions EnableDelayedExpansion

set "ROOT=%~dp0"
set "HOST=%~1"
set "PORT=%~2"
set "MIN_JAVA_MAJOR=8"

if "%HOST%"=="" set "HOST=127.0.0.1"
if "%PORT%"=="" set "PORT=18080"

call :check_java_runtime
if errorlevel 1 exit /b 1

if not exist "%ROOT%bin\BpDemoClient.jar" (
  echo [ERROR] Missing executable jar: %ROOT%bin\BpDemoClient.jar
  echo [HINT] Run: 1-compile.bat
  exit /b 1
)

java -jar "%ROOT%bin\BpDemoClient.jar" %HOST% %PORT%
exit /b %errorlevel%

:check_java_runtime
call :require_cmd java
if errorlevel 1 exit /b 1
call :check_java_version
if errorlevel 1 exit /b 1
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
echo        Then reopen cmd/terminal and verify: java -version
exit /b 0
