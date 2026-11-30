@echo off
rem Add the portable toolchain to PATH for this console only.
rem Run it from anywhere:  E:\animime_tool\env.cmd
set "PATH=%~dp0node;%~dp0ffmpeg\bin;%PATH%"
node -v
ffmpeg -version 2>&1 | findstr /b "ffmpeg version"
