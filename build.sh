#!/bin/sh
# Сборка OptimizerPC.exe (Mono mcs) и OptimizerPC.zip из папки app
# Build OptimizerPC.exe (Mono mcs) and OptimizerPC.zip from the app folder
#
# Подпись .exe (по желанию): если заданы SIGN_PFX (путь к .pfx) и SIGN_PASS,
# а osslsigncode установлен, файл будет подписан. Подписанный файл
# не вызывает предупреждения SmartScreen «Неизвестный издатель».
set -e
cd "$(dirname "$0")"
mkdir -p dist

# Версия — одна на всё: из app/Common.ps1
VERSION=$(sed -n "s/^\$OptVersion *= *'\([0-9.rc-]*\)'.*/\1/p" app/Common.ps1 | tr -d '\r')
[ -n "$VERSION" ] || { echo "OptVersion not found in app/Common.ps1"; exit 1; }
NUMERIC_VERSION=${VERSION%%-*}
cat > dist/AssemblyVersion.cs <<CS
[assembly: System.Reflection.AssemblyVersion("$NUMERIC_VERSION.0")]
[assembly: System.Reflection.AssemblyFileVersion("$NUMERIC_VERSION.0")]
[assembly: System.Reflection.AssemblyInformationalVersion("$VERSION")]
CS

RES=""
for f in app/*; do n=$(basename "$f"); RES="$RES -resource:$f,app/$n"; done
mcs -target:winexe -platform:anycpu -optimize+ -sdk:4.5 -r:System.Windows.Forms.dll \
    -win32icon:app/app.ico $RES -out:dist/OptimizerPC.exe launcher/Launcher.cs dist/AssemblyVersion.cs
rm -f dist/AssemblyVersion.cs

if [ -n "$SIGN_PFX" ] && [ -n "$SIGN_PASS" ] && command -v osslsigncode >/dev/null 2>&1; then
    osslsigncode sign -pkcs12 "$SIGN_PFX" -pass "$SIGN_PASS" -n "OptimizerPC" \
        -t http://timestamp.digicert.com -in dist/OptimizerPC.exe -out dist/OptimizerPC-signed.exe
    mv dist/OptimizerPC-signed.exe dist/OptimizerPC.exe
    echo "OptimizerPC.exe signed"
fi

rm -f dist/OptimizerPC.zip
mkdir -p dist/pkg/OptimizerPC && cp -r app OptimizerPC.bat README.md PERFORMANCE.md LICENSE dist/pkg/OptimizerPC/
(cd dist/pkg && zip -qrX ../OptimizerPC.zip OptimizerPC) && rm -rf dist/pkg
echo "OptimizerPC $VERSION"
ls -la dist
