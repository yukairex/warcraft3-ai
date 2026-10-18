@echo off
rem Copy the AI maps into Warcraft III's Maps folder; "install.bat play" also
rem launches the game straight into EchoIsles_AI.
setlocal
for /f "usebackq delims=" %%D in (`powershell -NoProfile -Command "[Environment]::GetFolderPath('MyDocuments')"`) do set "DOCS=%%D"
set "DEST=%DOCS%\Warcraft III\Maps\AI"
if not exist "%DEST%" mkdir "%DEST%"
copy /Y "%~dp0dist\*.w3x" "%DEST%\" >nul || (echo copy failed & exit /b 1)
echo Installed to %DEST%
dir /b "%DEST%\*.w3x"

if /i not "%1"=="play" goto :eof
set "WC3=%ProgramFiles(x86)%\Warcraft III\_retail_\x86_64\Warcraft III.exe"
if not exist "%WC3%" set "WC3=%ProgramFiles%\Warcraft III\_retail_\x86_64\Warcraft III.exe"
if not exist "%WC3%" (echo Warcraft III.exe not found, start the game manually & goto :eof)
start "" "%WC3%" -launch -loadfile "%DEST%\EchoIsles_AI.w3x"
