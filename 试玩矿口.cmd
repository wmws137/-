@echo off
setlocal
set "mine_engine="
for %%G in (godot.exe godot4.exe) do if not defined mine_engine if not "%%~$PATH:G"=="" set "mine_engine=%%~$PATH:G"
if not defined mine_engine if exist "D:\Godot_4.6.2\Godot.exe" set "mine_engine=D:\Godot_4.6.2\Godot.exe"
if not defined mine_engine (
  echo Godot 4.6 is required. Add godot.exe to PATH or open project.godot.
  pause
  exit /b 1
)
for /d %%D in ("%~dp0*") do if exist "%%~fD\first_shift\first_shift.tscn" if exist "%%~fD\project.godot" (
  start "" "%mine_engine%" --path "%%~fD"
  exit /b 0
)
echo The first shift project could not be found beside this launcher.
pause
exit /b 1
