#!/bin/sh
# Сборка OptimizerPC.exe (Mono mcs) и OptimizerPC.zip из папки app
# Build OptimizerPC.exe (Mono mcs) and OptimizerPC.zip from the app folder
set -e
cd "$(dirname "$0")"
mkdir -p dist
RES=""
for f in app/*; do n=$(basename "$f"); RES="$RES -resource:$f,app/$n"; done
mcs -target:winexe -platform:anycpu -optimize+ -sdk:4.5 -r:System.Windows.Forms.dll \
    -win32icon:app/app.ico $RES -out:dist/OptimizerPC.exe launcher/Launcher.cs
rm -f dist/OptimizerPC.zip
mkdir -p dist/pkg/OptimizerPC && cp -r app OptimizerPC.bat dist/pkg/OptimizerPC/
(cd dist/pkg && zip -qrX ../OptimizerPC.zip OptimizerPC) && rm -rf dist/pkg
ls -la dist
