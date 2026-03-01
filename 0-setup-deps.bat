@echo off
setlocal EnableExtensions EnableDelayedExpansion

set "ROOT=%~dp0"
set "LIB=%ROOT%lib"

if not exist "%LIB%" mkdir "%LIB%"

set "DOWNLOADER="
where curl >nul 2>nul
if not errorlevel 1 set "DOWNLOADER=curl"
if not defined DOWNLOADER (
  where wget >nul 2>nul
  if not errorlevel 1 set "DOWNLOADER=wget"
)

if not defined DOWNLOADER (
  echo [ERROR] Neither curl nor wget was found.
  echo [HINT] Install one of them, then re-run this script.
  echo        curl download: https://curl.se/windows/
  echo        wget download: https://www.gnu.org/software/wget/
  echo        winget example: winget install cURL.cURL
  exit /b 1
)

echo [INFO] using downloader: %DOWNLOADER%

call :ensure_dep "netty-common-4.1.100.Final.jar" "660474" "https://repo1.maven.org/maven2/io/netty/netty-common/4.1.100.Final/netty-common-4.1.100.Final.jar"
if errorlevel 1 exit /b 1
call :ensure_dep "netty-buffer-4.1.100.Final.jar" "306739" "https://repo1.maven.org/maven2/io/netty/netty-buffer/4.1.100.Final/netty-buffer-4.1.100.Final.jar"
if errorlevel 1 exit /b 1
call :ensure_dep "netty-transport-4.1.100.Final.jar" "489999" "https://repo1.maven.org/maven2/io/netty/netty-transport/4.1.100.Final/netty-transport-4.1.100.Final.jar"
if errorlevel 1 exit /b 1
call :ensure_dep "netty-resolver-4.1.100.Final.jar" "37795" "https://repo1.maven.org/maven2/io/netty/netty-resolver/4.1.100.Final/netty-resolver-4.1.100.Final.jar"
if errorlevel 1 exit /b 1

echo [OK] all Netty dependencies are ready in: %LIB%
exit /b 0

:ensure_dep
set "FILE=%~1"
set "EXPECTED_SIZE=%~2"
set "URL=%~3"
set "TARGET=%LIB%\%FILE%"

if exist "%TARGET%" (
  for %%I in ("%TARGET%") do set "CURRENT_SIZE=%%~zI"
  if "!CURRENT_SIZE!"=="%EXPECTED_SIZE%" (
    echo [OK] exists: %FILE% ^(size=!CURRENT_SIZE!^)
    exit /b 0
  )
  echo [WARN] size mismatch, re-downloading: %FILE% ^(current=!CURRENT_SIZE! expected=%EXPECTED_SIZE%^)
) else (
  echo [INFO] downloading: %FILE%
)

if /i "%DOWNLOADER%"=="curl" (
  curl -fL -o "%TARGET%.part" "%URL%"
  if errorlevel 1 (
    echo [ERROR] Download failed: %URL%
    del /q "%TARGET%.part" >nul 2>nul
    exit /b 1
  )
) else (
  wget -O "%TARGET%.part" "%URL%"
  if errorlevel 1 (
    echo [ERROR] Download failed: %URL%
    del /q "%TARGET%.part" >nul 2>nul
    exit /b 1
  )
)

move /y "%TARGET%.part" "%TARGET%" >nul
for %%I in ("%TARGET%") do set "ACTUAL_SIZE=%%~zI"
if not "!ACTUAL_SIZE!"=="%EXPECTED_SIZE%" (
  echo [ERROR] Size check failed for %TARGET%
  echo         expected=%EXPECTED_SIZE% actual=!ACTUAL_SIZE!
  exit /b 1
)
echo [OK] downloaded: %FILE% ^(size=%EXPECTED_SIZE%^)
exit /b 0
