# Prints the latest Windows screenshots, newest first: 10, or as many as you ask (shots.ps1 25).
#
# Windows keeps screenshots in a folder of their own, so every picture in it counts.
# A shot that is only in the clipboard (Win+Shift+S on Windows 10) is first saved to
# ~/.cache/dragless. Keep this file ASCII: Windows PowerShell 5.1 reads it as ANSI.
param([string]$Asked = '')

$ErrorActionPreference = 'Stop'
$Default = 10
$ClipboardWait = 6  # s
$Readable = '.png', '.jpg', '.jpeg', '.gif', '.webp'
$Invariant = [Globalization.CultureInfo]::InvariantCulture
# Written as raw UTF-8, otherwise non-English file names come out broken.
$Out = New-Object IO.StreamWriter ([Console]::OpenStandardOutput()), (New-Object Text.UTF8Encoding $false)

function Get-Folders {
    $found = @()
    # Windows itself knows where the folder is, even if the user or OneDrive has moved it.
    try { $found += (New-Object -ComObject Shell.Application).NameSpace('shell:Screenshots').Self.Path } catch { }
    $pictures = [Environment]::GetFolderPath('MyPictures')
    if ($pictures) { $found += Join-Path $pictures 'Screenshots' }
    @($found | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Container) } | Sort-Object -Unique)
}

function Get-Cache {
    foreach ($base in (Join-Path $env:USERPROFILE '.cache'), $env:TEMP) {
        try {
            $dir = Join-Path $base 'dragless'
            [void][IO.Directory]::CreateDirectory($dir)
            $probe = Join-Path $dir ".probe-$PID"
            [IO.File]::WriteAllText($probe, '')
            [IO.File]::Delete($probe)
            return $dir
        } catch { }
    }
}

function Get-Pictures($dirs) {
    @($dirs | Where-Object { $_ } | ForEach-Object { Get-ChildItem -LiteralPath $_ -File } |
        Where-Object { $Readable -contains $_.Extension.ToLower() } |
        Sort-Object CreationTimeUtc, Name -Descending)
}

$SaveClipboardShot = {
    param([string[]]$newest, [string]$cache)
    $ErrorActionPreference = 'Stop'
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing

    function Get-PixelHash($image) {
        $area = New-Object Drawing.Rectangle 0, 0, $image.Width, $image.Height
        $format = [Drawing.Imaging.PixelFormat]::Format24bppRgb
        $copy = $image.Clone($area, $format)
        $bits = $copy.LockBits($area, [Drawing.Imaging.ImageLockMode]::ReadOnly, $format)
        try {
            $bytes = New-Object byte[] ([Math]::Abs($bits.Stride) * $bits.Height)
            [Runtime.InteropServices.Marshal]::Copy($bits.Scan0, $bytes, 0, $bytes.Length)
        } finally { $copy.UnlockBits($bits); $copy.Dispose() }
        $sha = [Security.Cryptography.SHA256]::Create()
        [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-', '').Substring(0, 16).ToLower()
    }

    function Test-SamePicture($file, $image, $hash) {
        $other = $null
        try {
            $other = New-Object Drawing.Bitmap $file
            $other.Width -eq $image.Width -and $other.Height -eq $image.Height -and (Get-PixelHash $other) -eq $hash
        } catch { $false } finally { if ($other) { $other.Dispose() } }
    }

    $data = [Windows.Forms.Clipboard]::GetDataObject()
    if (-not $data -or -not [Windows.Forms.Clipboard]::ContainsImage()) { return }
    # A picture copied from a browser, a document or Explorer also carries text, HTML or a file name.
    if (@($data.GetFormats($false)) -match 'HTML|Text|Rich|FileDrop|FileName|FileGroup') { return }
    $image = [Drawing.Bitmap][Windows.Forms.Clipboard]::GetImage()
    if (-not $image) { return }
    $hash = Get-PixelHash $image
    # Windows 11 puts the same shot into the folder and into the clipboard.
    foreach ($file in $newest) { if (Test-SamePicture $file $image $hash) { return } }
    # Seen before: the file stays as it is, so its time is when it was first seen.
    $path = Join-Path $cache "clipboard-$hash.png"
    if (-not (Test-Path -LiteralPath $path)) { $image.Save($path, [Drawing.Imaging.ImageFormat]::Png) }
}

# Reading the clipboard can hang when the program that filled it hangs, so it gets a few
# seconds on a thread of its own. Returns $false if they were not enough.
function Save-ClipboardShot($files, $cache) {
    $space = [RunspaceFactory]::CreateRunspace()
    $space.ApartmentState = 'STA'
    $space.Open()
    $job = [PowerShell]::Create()
    $job.Runspace = $space
    [void]$job.AddScript($SaveClipboardShot).AddArgument([string[]]@($files | Select-Object -First 3 | ForEach-Object { $_.FullName })).AddArgument($cache)
    $running = $job.BeginInvoke()
    if (-not $running.AsyncWaitHandle.WaitOne($ClipboardWait * 1000)) { return $false }
    try { [void]$job.EndInvoke($running) } catch { }  # no clipboard here, for example in a sandbox
    $job.Dispose()
    $space.Dispose()
    $true
}

function Get-Ago($taken) {
    $m = [Math]::Floor(((Get-Date) - $taken).TotalMinutes)
    if ($m -lt 1) { return 'just now' }
    if ($m -lt 60) { return "$m min ago" }
    if ($m -lt 60 * 24) { return "$([Math]::Floor($m / 60)) h ago" }
    "$([Math]::Floor($m / (60 * 24))) d ago"
}

try {
    $count = $Default
    if ($Asked -match '^[0-9]{1,6}$') { $count = [Math]::Max(1, [int]$Asked) }
    $folders = Get-Folders
    $files = Get-Pictures $folders
    $cache = Get-Cache
    $saved = @()
    $answered = $true
    if ($cache) {
        try { $answered = Save-ClipboardShot $files $cache } catch { }
        $saved = @(Get-Pictures $cache | Where-Object { $_.Name -like 'clipboard-*.png' })
        $saved | Select-Object -Skip $Default | Remove-Item -Force -ErrorAction SilentlyContinue
        $saved = @($saved | Select-Object -First $Default)
    }
    $every = @(@($files) + @($saved) | Sort-Object CreationTimeUtc, Name -Descending)
    $shots = @($every | Select-Object -First $count)
    if (-not $shots) {
        $Out.WriteLine('No screenshots in the Screenshots folder or in the clipboard. ' +
            'Tell the user: take one with Win+PrtScn or Win+Shift+S.')
    }
    $i = 0
    foreach ($shot in $shots) {
        $i++
        $clock = $shot.CreationTime.ToString('MMM dd HH:mm:ss', $Invariant)
        $note = if ($saved -contains $shot) { 'from the clipboard, first seen ' } else { '' }
        $Out.WriteLine("$i. $($shot.FullName) ($note$clock, $(Get-Ago $shot.CreationTime))")
    }
    if ($every.Count -gt $shots.Count) {
        $Out.WriteLine("Shown: $($shots.Count) of $($every.Count). For more, run this script with a number.")
    }
    if (-not $answered) {
        $Out.WriteLine('Warning: the clipboard did not answer, a screenshot that is only there may be missing.')
    }
} catch {
    $Out.WriteLine("Could not list the screenshots: $($_.Exception.Message)")
} finally {
    $Out.Flush()
}
if (-not $answered) { [Environment]::Exit(0) }  # a plain exit would wait for the stuck thread
exit 0
