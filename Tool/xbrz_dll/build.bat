@echo off
rem Compila xbrz.dll (64 bits) a partir do codigo em Tool\xBRZ_1.9 usando o Visual Studio 2022.
rem O xBRZ 1.9 usa "[&] -> bool" (lambda sem parenteses, C++23) que o MSVC nao aceita:
rem compila uma copia com "[&]() -> bool" (mesmo significado). O original nao e alterado.
setlocal
set VCVARS="C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat"
if not exist %VCVARS% (
  echo Visual Studio 2022 nao encontrado: ajuste VCVARS neste arquivo.
  exit /b 1
)
call %VCVARS% >nul
cd /d "%~dp0"
powershell -NoProfile -Command "(Get-Content -Raw '..\xBRZ_1.9\xbrz.cpp') -replace '\[&\]\s*->\s*bool', '[&]() -> bool' | Set-Content -Encoding utf8 'xbrz_msvc.cpp'"
cl /nologo /O2 /EHsc /std:c++20 /LD /DNDEBUG /I..\xBRZ_1.9 xbrz_c.cpp xbrz_msvc.cpp /Fe:xbrz.dll /link /NOLOGO
set ERR=%ERRORLEVEL%
del /q *.obj *.exp *.lib xbrz_msvc.cpp 2>nul
exit /b %ERR%
