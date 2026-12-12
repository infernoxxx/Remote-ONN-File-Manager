# Listing and deleting on the onn. Needs $settings and Invoke-Adb from the caller.
# Keep this file ASCII.

# Quote a path for the shell on the device.
function Quote-Remote([string]$path) { "'" + $path.Replace("'", "'\''") + "'" }

# Quote one argument for the Windows command line that starts adb.
function Quote-Arg([string]$text) {
    $escaped = $text -replace '(\\*)"', '$1$1\"'
    $escaped = $escaped -replace '(\\+)$', '$1$1'
    '"' + $escaped + '"'
}

function Invoke-Remote([string]$command, [int]$timeoutSec = 15) {
    Invoke-Adb ('-s {0} shell {1}' -f $settings.Device, (Quote-Arg $command)) $timeoutSec
}

# Returns @{ Ok; Items }. Folders first, then by name.
function Get-RemoteList([string]$path) {
    $dir = $path.TrimEnd('/') + '/'
    $run = Invoke-Remote ("cd " + (Quote-Remote $dir) + " && { find . -mindepth 1 -maxdepth 1 -exec stat -c '%F|%s|%Y|%n' {} + 2>/dev/null; echo LISTED; }") 60
    $lines = $run.Text -split "`r?`n"
    if ($lines -notcontains 'LISTED') { return @{ Ok = $false; Items = @(); Error = $run.Text } }
    $items = foreach ($line in $lines) {
        $f = $line.Split([char[]]'|', 4)
        if ($f.Count -ne 4) { continue }
        $name = $f[3] -replace '^\./', ''
        [pscustomobject]@{
            Name     = $name
            Path     = $path.TrimEnd('/') + '/' + $name
            IsFolder = $f[0] -eq 'directory'
            IsLink   = $f[0] -eq 'symbolic link'
            Size     = [long]$f[1]
            Modified = ([DateTimeOffset]::FromUnixTimeSeconds([long]$f[2])).LocalDateTime
        }
    }
    @{ Ok = $true; Items = @($items | Sort-Object @{ Expression = 'IsFolder'; Descending = $true }, Name) }
}

# Only things inside a drive can be deleted: never a drive itself or the Android system folder.
function Test-CanDelete([string]$path) {
    if ($path -match '(^|/)\.\.?(/|$)' -or $path.Contains('//')) { return $false }
    if ($path -match '^/sdcard/(.+)$') { $inside = $Matches[1] }
    elseif ($path -match '^/storage/emulated/\d+/(.+)$') { $inside = $Matches[1] }
    elseif ($path -match '^/storage/(?!emulated(/|$)|self(/|$))[^/]+/(.+)$') { $inside = $Matches[3] }
    else { return $false }
    $inside -ne '' -and $inside -notmatch '^Android(/|$)'
}

function Remove-RemoteItem([string]$path) {
    if (-not (Test-CanDelete $path)) { return $false }
    $q = Quote-Remote $path
    $run = Invoke-Remote "rm -rf -- $q && test ! -e $q && echo REMOVED" 300
    ($run.Text -split "`r?`n") -contains 'REMOVED'
}

# Drives plugged into the onn: everything under /storage except the internal storage entries.
# Returns @{ Ok; Drives }.
function Get-UsbDrives {
    $list = Get-RemoteList '/storage'
    @{ Ok = $list.Ok; Drives = @($list.Items | Where-Object { $_.IsFolder -and $_.Name -ne 'emulated' -and $_.Name -ne 'self' }) }
}

# The top level shows friendly names in place of the raw /storage entries.
function Get-TopLevel {
    $usb = Get-UsbDrives
    if (-not $usb.Ok) { return @{ Ok = $false; Items = @() } }
    $places = @([pscustomobject]@{ Name = 'Internal storage'; Path = '/sdcard'; IsFolder = $true; IsLink = $false; Size = 0; Modified = $null })
    foreach ($d in $usb.Drives) {
        $name = if ($usb.Drives.Count -gt 1) { "USB drive ($($d.Name))" } else { 'USB drive' }
        $places += [pscustomobject]@{ Name = $name; Path = $d.Path; IsFolder = $true; IsLink = $false; Size = 0; Modified = $null }
    }
    @{ Ok = $true; Items = $places }
}
