@echo off
setlocal
pushd "%~dp0app" || exit /b 1
set "bin=build\windows\x64\runner\Release"
if not exist "%bin%\pinwork.exe" (
    call flutter pub get --enforce-lockfile || goto error
    call flutter build windows --release --no-pub || goto error
)
start "" /D "%CD%\%bin%" "%CD%\%bin%\pinwork.exe" || goto error
popd
exit /b 0

:error
echo Pinwork se nepodarilo spustit. Prvni sestaveni vyzaduje Flutter a Visual Studio s C++.
pause
popd
exit /b 1
