# 王者荣耀 护甲免伤计算器 - APK 构建脚本
# 手工链路：aapt2 compile -> aapt2 link -> javac -> d8 -> 打 zip -> zipalign -> apksigner
# 依赖：C:\Android (build-tools 34.0.0 + platforms\android-33) + JDK 17
# 注意：aapt2 不认中文路径，先把工程镜像到 C:\hokapk 再编。

$ErrorActionPreference = 'Continue'

$ROOT   = Split-Path $PSScriptRoot -Parent
$SRCAPP = $PSScriptRoot
$WORK   = 'C:\hokapk'
$APP    = Join-Path $WORK 'src'
$SDK    = 'C:\Android'
$BT     = Join-Path $SDK 'build-tools\34.0.0'
$ANDROID_JAR = Join-Path $SDK 'platforms\android-33\android.jar'

$aapt2     = Join-Path $BT 'aapt2.exe'
$zipalign  = Join-Path $BT 'zipalign.exe'
$apksigner = Join-Path $BT 'apksigner.bat'
$d8bat     = Join-Path $BT 'd8.bat'

$BUILD   = Join-Path $WORK 'build'
$GEN     = Join-Path $BUILD 'gen'
$OBJ     = Join-Path $BUILD 'obj'
$DEX     = Join-Path $BUILD 'dex'
$ASSETS  = Join-Path $APP 'assets'
$KS_SAVE = Join-Path $SRCAPP 'hokarmor.keystore'
$KS_PASS = 'hokarmor'

function Step($n) { Write-Host "`n[$n]" -ForegroundColor Cyan }
function Ok($m)   { Write-Host "  OK  $m" -ForegroundColor Green }
function Fail($m) { Write-Host "  FAIL  $m" -ForegroundColor Red; exit 1 }

Write-Host "project root: $ROOT"
if (-not (Test-Path (Join-Path $ROOT 'app.html'))) { Fail 'app.html not found' }
if (-not (Test-Path $ANDROID_JAR)) { Fail "android.jar not found: $ANDROID_JAR" }

# ---------- 0. 镜像到 ASCII 工作目录 ----------
Step '0/9 mirror to C:\hokapk'
Remove-Item $WORK -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force -Path $APP | Out-Null
Copy-Item (Join-Path $SRCAPP 'AndroidManifest.xml') $APP -Force
Copy-Item (Join-Path $SRCAPP 'res') $APP -Recurse -Force
Copy-Item (Join-Path $SRCAPP 'src') $APP -Recurse -Force
New-Item -ItemType Directory -Force -Path $ASSETS, $GEN, $OBJ, $DEX | Out-Null
if (Test-Path $KS_SAVE) { Copy-Item $KS_SAVE $APP -Force; Ok 'keystore reused' }
Ok "mirrored: $APP"

# ---------- 1. 网页资源 ----------
Step '1/9 copy web assets'
Copy-Item (Join-Path $ROOT 'app.html') $ASSETS -Force
Ok ("app.html {0:N1} KB" -f ((Get-Item (Join-Path $ASSETS 'app.html')).Length / 1KB))

# ---------- 2. 图标 ----------
Step '2/9 generate launcher icons'
Add-Type -AssemblyName System.Drawing
$srcImg = [System.Drawing.Image]::FromFile((Join-Path $ROOT 'icon-512.png'))
$dpis = [ordered]@{ 'mdpi' = 48; 'hdpi' = 72; 'xhdpi' = 96; 'xxhdpi' = 144; 'xxxhdpi' = 192 }
foreach ($k in $dpis.Keys) {
    $size = $dpis[$k]
    $dir = Join-Path $APP "res\mipmap-$k"
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $bmp = New-Object System.Drawing.Bitmap($size, $size)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.DrawImage($srcImg, 0, 0, $size, $size)
    $g.Dispose()
    $bmp.Save((Join-Path $dir 'ic_launcher.png'), [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
}
$srcImg.Dispose()
Ok '5 dpi icons done'

# ---------- 3. aapt2 compile ----------
Step '3/9 aapt2 compile'
$resZip = Join-Path $BUILD 'res.zip'
& $aapt2 compile --dir (Join-Path $APP 'res') -o $resZip 2>&1 | ForEach-Object { "    $_" }
if ($LASTEXITCODE -ne 0 -or -not (Test-Path $resZip)) { Fail 'aapt2 compile' }
Ok ("res.zip {0:N1} KB" -f ((Get-Item $resZip).Length / 1KB))

# ---------- 4. aapt2 link ----------
Step '4/9 aapt2 link'
$baseApk = Join-Path $BUILD 'base.apk'
Push-Location $APP
& $aapt2 link `
    -o $baseApk `
    -I $ANDROID_JAR `
    --manifest AndroidManifest.xml `
    -R $resZip `
    --java $GEN `
    -A $ASSETS `
    --min-sdk-version 24 `
    --target-sdk-version 33 `
    --version-code 1 `
    --version-name "1.0" `
    --auto-add-overlay 2>&1 | ForEach-Object { "    $_" }
$code = $LASTEXITCODE
Pop-Location
if ($code -ne 0) { Fail 'aapt2 link' }
Ok ("base.apk {0:N1} KB" -f ((Get-Item $baseApk).Length / 1KB))

# ---------- 5. javac ----------
Step '5/9 javac'
$rJava = Get-ChildItem $GEN -Recurse -Filter 'R.java' | Select-Object -First 1
if (-not $rJava) { Fail 'R.java missing' }
$javaFiles = @($rJava.FullName) + (Get-ChildItem (Join-Path $APP 'src') -Recurse -Filter '*.java' | ForEach-Object FullName)
Write-Host "  sources: $($javaFiles.Count)"
& javac -encoding UTF-8 -source 8 -target 8 -nowarn -classpath $ANDROID_JAR -d $OBJ @javaFiles 2>&1 |
    ForEach-Object { "    $_" }
if ($LASTEXITCODE -ne 0) { Fail 'javac' }
$classCount = (Get-ChildItem $OBJ -Recurse -Filter '*.class').Count
Ok "$classCount classes"

# ---------- 6. d8 ----------
Step '6/9 d8'
$classFiles = (Get-ChildItem $OBJ -Recurse -Filter '*.class' | ForEach-Object { '"' + $_.FullName + '"' })
& cmd /c ('"' + $d8bat + '" --lib "' + $ANDROID_JAR + '" --min-api 24 --output "' + $DEX + '" ' + ($classFiles -join ' ')) 2>&1 |
    ForEach-Object { "    $_" }
if ($LASTEXITCODE -ne 0) { Fail 'd8' }
$dexFile = Join-Path $DEX 'classes.dex'
if (-not (Test-Path $dexFile)) { Fail 'classes.dex missing' }
Ok ("classes.dex {0:N1} KB" -f ((Get-Item $dexFile).Length / 1KB))

# ---------- 7. 把 dex 塞进 apk ----------
Step '7/9 pack classes.dex into apk'
$stage = Join-Path $BUILD 'stage.apk'
$pyFile = Join-Path $BUILD 'pack.py'
@"
import zipfile, shutil
shutil.copy(r'$baseApk', r'$stage')
with zipfile.ZipFile(r'$stage', 'a', zipfile.ZIP_DEFLATED) as z:
    z.write(r'$dexFile', 'classes.dex')
with zipfile.ZipFile(r'$stage') as z:
    names = z.namelist()
print('  entries:', len(names), '| has dex:', 'classes.dex' in names)
for n in names:
    if n.startswith('assets/') or n.endswith('.dex'):
        print('   ', n)
"@ | Out-File -FilePath $pyFile -Encoding ascii
python $pyFile
if ($LASTEXITCODE -ne 0) { Fail 'pack dex' }
Ok ("stage.apk {0:N1} KB" -f ((Get-Item $stage).Length / 1KB))

# ---------- 8. zipalign ----------
Step '8/9 zipalign'
$aligned = Join-Path $BUILD 'aligned.apk'
& $zipalign -f -p 4 $stage $aligned 2>&1 | ForEach-Object { "    $_" }
if ($LASTEXITCODE -ne 0) { Fail 'zipalign' }
Ok ("aligned.apk {0:N1} KB" -f ((Get-Item $aligned).Length / 1KB))

# ---------- 9. 签名 ----------
Step '9/9 sign'
$ks = Join-Path $APP 'hokarmor.keystore'
if (-not (Test-Path $ks)) {
    Write-Host '  generating keystore (first run)'
    & keytool -genkeypair -v -keystore $ks -alias hokarmor -keyalg RSA -keysize 2048 -validity 10000 `
        -storepass $KS_PASS -keypass $KS_PASS `
        -dname "CN=SuGongFang, OU=Personal, O=SuGongFang, L=Shenyang, ST=Liaoning, C=CN" 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { Fail 'keytool' }
    Copy-Item $ks $KS_SAVE -Force
    Ok 'keystore saved back to project'
}
$outLocal = Join-Path $BUILD 'hok-armor.apk'
& cmd /c ('"' + $apksigner + '" sign --ks "' + $ks + '" --ks-pass pass:' + $KS_PASS + ' --key-pass pass:' + $KS_PASS +
    ' --min-sdk-version 24 --v1-signing-enabled true --v2-signing-enabled true --v3-signing-enabled true --out "' +
    $outLocal + '" "' + $aligned + '"') 2>&1 | ForEach-Object { "    $_" }
if ($LASTEXITCODE -ne 0) { Fail 'apksigner sign' }

Write-Host "`n[verify]" -ForegroundColor Cyan
& cmd /c ('"' + $apksigner + '" verify --print-certs "' + $outLocal + '"') 2>&1 |
    ForEach-Object { "    $_" }
if ($LASTEXITCODE -ne 0) { Fail 'apksigner verify' }

$outApk = Join-Path $ROOT 'hok-armor.apk'
Copy-Item $outLocal $outApk -Force
$size = (Get-Item $outApk).Length / 1MB
Write-Host ("`nBUILD OK: $outApk  ({0:N2} MB)" -f $size) -ForegroundColor Green
