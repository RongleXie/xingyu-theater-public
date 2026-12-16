$ErrorActionPreference = 'Stop'
$release = Resolve-Path 'build/windows/x64/runner/Release'
$files = @('xingyu.exe','flutter_windows.dll','video_player_win_plugin.dll','data/app.so','data/icudtl.dat')
foreach ($name in $files) {
  if (!(Test-Path -LiteralPath (Join-Path $release $name))) { throw "Missing $name" }
}
foreach ($name in 'dawn','dusk','stars') {
  $media = "assets/media/$name.mp4"
  if ((Get-FileHash $media).Hash -ne (Get-FileHash "$release/data/flutter_assets/$media").Hash) { throw "Changed fixture $name" }
}
$vs = & "${env:ProgramFiles(x86)}/Microsoft Visual Studio/Installer/vswhere.exe" -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
$dump = Get-ChildItem "$vs/VC/Tools/MSVC/*/bin/Hostx64/x64/dumpbin.exe" | Sort-Object FullName | Select-Object -Last 1
foreach ($name in $files[0..2]) {
  $path = Join-Path $release $name
  if (!(& $dump.FullName /headers $path | Select-String '8664 machine')) { throw "Wrong architecture in $name" }
  & $dump.FullName /dependents $path
  if ($LASTEXITCODE) { throw "Failed to inspect $name" }
  Get-FileHash $path
}
