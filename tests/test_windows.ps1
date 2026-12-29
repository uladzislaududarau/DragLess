# Run on Windows: powershell -ExecutionPolicy Bypass -File tests\test_windows.ps1
# Works on a throwaway profile folder, but it does use the real clipboard.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$source = Join-Path (Split-Path $PSScriptRoot) 'skills\sc'
$work = Join-Path $env:TEMP "dragless test $PID"          # the space is on purpose
$skill = Join-Path $work 'sc'
$shots = Join-Path ([Environment]::GetFolderPath('MyPictures')) 'Screenshots'
$cache = Join-Path $env:USERPROFILE '.cache\dragless'
if (-not $env:CI -and ((Test-Path $shots) -or (Test-Path $cache))) { throw 'This would touch your own screenshots. Run it in CI.' }
[void](New-Item -ItemType Directory -Force $work, $shots)
Copy-Item -Recurse $source $skill
$failed = 0

function Run($file, $arguments) {
    $p = New-Object Diagnostics.Process
    $p.StartInfo.FileName = $file; $p.StartInfo.Arguments = $arguments
    $p.StartInfo.UseShellExecute = $false
    $p.StartInfo.RedirectStandardOutput = $true; $p.StartInfo.RedirectStandardError = $true
    $p.StartInfo.StandardOutputEncoding = [Text.Encoding]::UTF8
    [void]$p.Start(); $text = $p.StandardOutput.ReadToEndAsync(); $err = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit(60000)) { $p.Kill(); throw "hangs: $file $arguments" }
    $text = $text.Result; $err = $err.Result
    if ($p.ExitCode) { throw "exit code $($p.ExitCode): $text $err" }
    @(($text -split "`r?`n") | Where-Object { $_ })
}
function List($number) { Run 'powershell.exe' "-NoProfile -ExecutionPolicy Bypass -File `"$skill\scripts\shots.ps1`" $number" }
function Names($lines) { @($lines | Where-Object { $_ -match '^\d+\. ' } | ForEach-Object { [IO.Path]::GetFileName(($_ -replace '^\d+\. ', '' -replace ' \([^()]*\)$', '')) }) }
function Picture($text, $w = 320, $h = 200) {
    $b = New-Object Drawing.Bitmap $w, $h; $g = [Drawing.Graphics]::FromImage($b); $g.Clear('White')
    $g.DrawString($text, (New-Object Drawing.Font 'Arial', 24), [Drawing.Brushes]::Black, 10, 10); $g.Dispose(); $b
}
function Shot($name, $minutesAgo, $dir = $shots) {
    $path = Join-Path $dir $name; (Picture $name).Save($path, [Drawing.Imaging.ImageFormat]::Png)
    (Get-Item -LiteralPath $path).CreationTime = (Get-Date).AddMinutes(-$minutesAgo)
}
# The clipboard is filled by a process that ends: while this one waits for the script, it cannot answer.
$clip = Join-Path $work 'clip.ps1'
Set-Content $clip @'
param($mode, $text)
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
if ($mode -eq 'clear') { [Windows.Forms.Clipboard]::Clear(); exit }
$b = New-Object Drawing.Bitmap 320, 200; $g = [Drawing.Graphics]::FromImage($b); $g.Clear('White')
$g.DrawString($text, (New-Object Drawing.Font 'Arial', 24), [Drawing.Brushes]::Black, 10, 10)
$d = New-Object Windows.Forms.DataObject; $d.SetImage($b)
if ($mode -eq 'web') { $d.SetData('HTML Format', '<img>') }
[Windows.Forms.Clipboard]::SetDataObject($d, $true)
'@
function Clip($mode, $text) { [void](Run 'powershell.exe' "-NoProfile -STA -ExecutionPolicy Bypass -File `"$clip`" $mode $text") }
function Reset { Clip clear; Get-ChildItem $shots, $cache -ErrorAction SilentlyContinue | Remove-Item -Force }
function Check($what, $ok, $details) { if ($ok) { "ok    $what" } else { "FAIL  $what : $($details -join ' | ')"; $script:failed++ } }
function Same($a, $b) { (@($a) -join '/') -eq (@($b) -join '/') }

Reset
$r = @(List); Check 'empty folder gives advice' ($r[0] -like 'No screenshots*') $r

$russian = -join [char[]](0x421, 0x43D, 0x438, 0x43C, 0x43E, 0x43A) + ' (1).png'
Shot 'Screenshot (1).png' 90; Shot $russian 5; Set-Content (Join-Path $shots 'desktop.ini') 'x'
$r = List; Check 'newest first, Russian name intact, other files ignored' (Same (Names $r) @($russian, 'Screenshot (1).png')) $r
Check 'time is readable' ($r[0] -match '\(\w{3} \d\d \d\d:\d\d:\d\d, 5 min ago\)$' -and $r[1] -match ', 1 h ago\)$') $r

Reset; 1..30 | ForEach-Object { Shot "$_.png" (100 - $_) }
$r = List; Check 'ten by default' (Same (Names $r) (30..21 | ForEach-Object { "$_.png" })) $r
Check 'says how many there are' ($r[-1] -like 'Shown: 10 of 30.*') $r
$r = List 25; Check 'any number' (Same (Names $r) (30..6 | ForEach-Object { "$_.png" })) $r
$r = List 500; Check 'more than there are' ((Names $r).Count -eq 30) $r
foreach ($bad in 'abc', '-5', '"3; ls"', '99999999999') { $r = List $bad; Check "bad number $bad" ((Names $r).Count -eq 10) $r }

Reset; Shot 'old.png' 60; Clip image clip
$r = List; $n = Names $r
Check 'clipboard shot comes first' ($n.Count -eq 2 -and $n[0] -like 'clipboard-*.png' -and $n[1] -eq 'old.png' -and $r[0] -match 'from the clipboard') $r
$saved = [Drawing.Image]::FromFile((Join-Path $cache $n[0])); Check 'clipboard shot is a real picture' ($saved.Width -eq 320 -and $saved.Height -eq 200) $saved.Size; $saved.Dispose()
Start-Sleep 1; Shot 'newer.png' 0
$r = List; Check 'a newer file goes above the same clipboard shot' ((Names $r)[0] -eq 'newer.png' -and (Names $r).Count -eq 3) $r

Reset; Shot 'same.png' 0; Clip image same.png
$r = List; Check 'the same shot in the folder and the clipboard is listed once' (Same (Names $r) 'same.png') $r

Reset; Shot 'file.png' 0
Clip web web
$r = List; Check 'a picture copied from a browser is not a screenshot' (Same (Names $r) 'file.png') $r

Reset; Shot 'a.png' 1
$sh = Join-Path (Split-Path (Split-Path (Get-Command git).Source)) 'bin\bash.exe'
$slashes = $skill.Replace('\', '/')
foreach ($dir in $skill, $slashes) {
    $r = Run $sh "-c `"sh '$dir/scripts/shots.sh'; echo ''`""; Check "Git Bash, $dir" (Same (Names $r) 'a.png') $r
}
$r = Run $sh "-c `"sh '$slashes/scripts/shots.sh' 1; echo ''`""; Check 'Git Bash with a number' (Same (Names $r) 'a.png') $r

$moved = Join-Path $work 'moved'; [void](New-Item -ItemType Directory $moved); Shot 'moved.png' 0 $moved
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'; $id = '{B7BEDE81-DF94-4682-A7D8-57A52620B86F}'
$before = (Get-ItemProperty $key).$id
Set-ItemProperty $key $id $moved
try { $r = List; Check 'a moved Screenshots folder is found' ((Names $r)[0] -eq 'moved.png') $r }
finally { if ($before) { Set-ItemProperty $key $id $before } else { Remove-ItemProperty $key $id } }

$t = Measure-Command { List }; Check "fast enough, $([int]$t.TotalMilliseconds) ms" ($t.TotalSeconds -lt 2) $t

# This process owns the clipboard and sleeps, like a program that hangs. Waiting for the
# script in the usual way would not do: Windows keeps answering for a process that waits.
$own = New-Object Windows.Forms.DataObject; $own.SetImage((Picture 'stuck'))
[Windows.Forms.Clipboard]::SetDataObject($own, $false)
$log = Join-Path $work 'stuck.txt'
$p = Start-Process powershell.exe "-NoProfile -ExecutionPolicy Bypass -File `"$skill\scripts\shots.ps1`"" -RedirectStandardOutput $log -PassThru -WindowStyle Hidden
[Threading.Thread]::Sleep(15000)
$ended = $p.HasExited; if (-not $ended) { $p.Kill() }
$r = @(Get-Content $log -Encoding UTF8)
Check 'a stuck clipboard does not stop the list' ($ended -and (Names $r) -contains 'a.png' -and $r[-1] -like 'Warning: the clipboard*') $r
[Windows.Forms.Clipboard]::Clear()
Reset; Remove-Item -Recurse -Force $work
if ($failed) { "$failed failed"; exit 1 }
'all passed'
