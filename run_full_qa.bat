@echo off
setlocal EnableExtensions
chcp 65001 >nul

set "REPO_ROOT=%~dp0"
if "%REPO_ROOT:~-1%"=="\" set "REPO_ROOT=%REPO_ROOT:~0,-1%"

if exist "C:\Program Files\Android\Android Studio\jbr\bin\java.exe" (
    set "JAVA_HOME=C:\Program Files\Android\Android Studio\jbr"
    set "PATH=%JAVA_HOME%\bin;%PATH%"
)

set "PYTHONIOENCODING=utf-8"
set "LOKY_MAX_CPU_COUNT=4"
set "PYTHONPATH=%REPO_ROOT%"

echo Starting TruckLink AI Full Automated QA Suite...
python "%REPO_ROOT%\qa\run_qa_suite.py" %*
set "QA_EXIT=%ERRORLEVEL%"

endlocal & exit /b %QA_EXIT%
