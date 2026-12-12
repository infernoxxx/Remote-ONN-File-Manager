# Remote ONN File Manager: drag files or folders onto the window to copy them to the onn over adb.
# Keep this file ASCII: Windows PowerShell 5.1 misreads UTF-8 without a BOM.
param(
    [switch]$AutoSend,      # start sending the paths given on the command line
    [switch]$ExitWhenDone,  # close after sending (for testing)
    [switch]$Browse,        # open the Browse onn window at start
    [Parameter(ValueFromRemainingArguments = $true)][string[]]$Paths
)

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$root = Split-Path $PSScriptRoot -Parent
$adb = Join-Path $PSScriptRoot 'platform-tools\adb.exe'
$settingsFile = Join-Path $root 'data\settings.json'
$logFile = Join-Path $root 'data\push.log'

New-Item -ItemType Directory -Force (Join-Path $root 'data') | Out-Null
$settings = @{ Device = ''; Destination = '/sdcard/Movies' }
if (Test-Path $settingsFile) {
    $saved = Get-Content $settingsFile -Raw | ConvertFrom-Json
    foreach ($k in @($settings.Keys)) { if ($saved.$k) { $settings[$k] = $saved.$k } }
}

function Write-Log($text) {
    Add-Content -Path $logFile -Value ('{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $text) -Encoding UTF8
}

# --- adb helpers ---
function Start-Adb([string]$arguments) {
    $info = New-Object System.Diagnostics.ProcessStartInfo
    $info.FileName = $adb
    $info.Arguments = $arguments
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $info.StandardErrorEncoding = [System.Text.Encoding]::UTF8
    $proc = [System.Diagnostics.Process]::Start($info)
    [pscustomobject]@{
        Process = $proc
        Out     = $proc.StandardOutput.ReadToEndAsync()
        Err     = $proc.StandardError.ReadToEndAsync()
    }
}

# Short commands only. Keeps the window painting while it waits.
function Invoke-Adb([string]$arguments, [int]$timeoutSec = 15) {
    $run = Start-Adb $arguments
    $deadline = (Get-Date).AddSeconds($timeoutSec)
    while (-not $run.Process.HasExited -and (Get-Date) -lt $deadline) {
        [System.Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 50
    }
    if (-not $run.Process.HasExited) {
        $run.Process.Kill()
        return [pscustomobject]@{ Code = -1; Text = 'timed out' }
    }
    $run.Process.WaitForExit()
    [pscustomobject]@{ Code = $run.Process.ExitCode; Text = ($run.Out.Result + $run.Err.Result).Trim() }
}

. (Join-Path $PSScriptRoot 'Remote.ps1')
. (Join-Path $PSScriptRoot 'Browser.ps1')

# File sizes under a path, one per line. Missing path gives nothing.
function Get-SizeCommand([string]$remote) {
    '-s {0} shell "find {1} -type f -exec stat -c %s {{}} + 2>/dev/null"' -f $settings.Device, (Quote-Remote $remote)
}

function Get-SizeSum([string]$text) {
    $sum = [long]0
    foreach ($line in ($text -split "`n")) {
        $n = [long]0
        if ([long]::TryParse($line.Trim(), [ref]$n)) { $sum += $n }
    }
    $sum
}

function Format-Size([long]$bytes) {
    if ($bytes -ge 1GB) { '{0:N2} GB' -f ($bytes / 1GB) }
    elseif ($bytes -ge 1MB) { '{0:N0} MB' -f ($bytes / 1MB) }
    else { '{0:N0} KB' -f ($bytes / 1KB) }
}

function Connect-Device {
    # The address goes onto adb's command line, so accept only host:port.
    if ($settings.Device -notmatch '^[A-Za-z0-9][A-Za-z0-9.\-]*:\d{1,5}$') { return $false }
    Invoke-Adb ('connect ' + $settings.Device) | Out-Null
    $state = Invoke-Adb ('-s {0} get-state' -f $settings.Device)
    $connected = $state.Code -eq 0 -and $state.Text -eq 'device'
    # Remember an address as soon as it works, even if nothing is sent.
    if ($connected) { $settings | ConvertTo-Json | Set-Content $settingsFile -Encoding UTF8 }
    $connected
}

if (-not (Test-Path -LiteralPath $adb)) {
    [void][System.Windows.Forms.MessageBox]::Show("adb.exe is missing. Download SDK Platform Tools and copy adb.exe, AdbWinApi.dll and AdbWinUsbApi.dll into:`n`n$(Split-Path $adb)`n`nSee README.md for the link.", 'Remote ONN File Manager', 'OK', 'Warning')
    exit 1
}

# --- window ---
$form = New-Object System.Windows.Forms.Form
$form.Text = 'Remote ONN File Manager'
$form.ClientSize = New-Object System.Drawing.Size(640, 450)
$form.MinimumSize = New-Object System.Drawing.Size(560, 380)
$form.StartPosition = 'CenterScreen'
$form.Font = New-Object System.Drawing.Font('Segoe UI', 9)
$form.AllowDrop = $true

function New-Control($type, $x, $y, $w, $h, $anchor, $text, $parent = $form) {
    $c = New-Object "System.Windows.Forms.$type"
    $c.SetBounds($x, $y, $w, $h)
    $c.Anchor = $anchor
    if ($text) { $c.Text = $text }
    $parent.Controls.Add($c)
    $c
}

New-Control Label 12 15 80 20 'Top,Left' 'onn address' | Out-Null
$deviceBox = New-Control TextBox 100 12 160 23 'Top,Left' $settings.Device
New-Control Label 275 15 45 20 'Top,Left' 'Folder' | Out-Null
$destBox = New-Control TextBox 322 12 212 23 'Top,Left,Right' $settings.Destination
$browseButton = New-Control Button 540 11 88 26 'Top,Right' 'Browse onn'

$list = New-Control ListView 12 46 616 270 'Top,Bottom,Left,Right'
$list.View = 'Details'
$list.FullRowSelect = $true
$list.AllowDrop = $true
[void]$list.Columns.Add('Name (drag files or folders here)', 370)
[void]$list.Columns.Add('Size', 90)
[void]$list.Columns.Add('Status', 130)

$addFiles = New-Control Button 12 324 100 28 'Bottom,Left' 'Add files...'
$addFolder = New-Control Button 118 324 100 28 'Bottom,Left' 'Add folder...'
$remove = New-Control Button 224 324 90 28 'Bottom,Left' 'Remove'
$help = New-Control Button 320 324 60 28 'Bottom,Left' 'Help'
$send = New-Control Button 432 324 100 28 'Bottom,Right' 'Send'
$cancel = New-Control Button 538 324 90 28 'Bottom,Right' 'Cancel'
$cancel.Enabled = $false

$bar = New-Control ProgressBar 12 362 616 20 'Bottom,Left,Right'
$bar.Maximum = 1000
$status = New-Control Label 12 390 616 50 'Bottom,Left,Right' $(if ($settings.Device) { 'Ready.' } else { 'First time? Enter your onn address above, ending in :5555. Press Help for setup.' })

# --- queue ---
function Add-Item([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return }
    $item = Get-Item -LiteralPath $path -Force
    $full = $item.FullName.TrimEnd('\')
    if ($item.PSIsContainer -and -not $item.Parent) { $status.Text = 'Pick a folder, not a whole drive.'; return }
    foreach ($row in $list.Items) { if ($row.Tag.Path -eq $full -and $row.SubItems[2].Text -ne 'Done') { return } }
    if ($item.PSIsContainer) {
        $size = [long](Get-ChildItem -LiteralPath $full -Recurse -File -Force | Measure-Object Length -Sum).Sum
        $name = $item.Name + '\'
    } else {
        $size = $item.Length
        $name = $item.Name
    }
    $row = New-Object System.Windows.Forms.ListViewItem($name)
    [void]$row.SubItems.Add((Format-Size $size))
    [void]$row.SubItems.Add('Waiting')
    $row.Tag = @{ Path = $full; Leaf = $item.Name; Size = $size }
    [void]$list.Items.Add($row)
}

$onDragEnter = {
    if ($_.Data.GetDataPresent([System.Windows.Forms.DataFormats]::FileDrop)) { $_.Effect = 'Copy' }
}
$onDrop = {
    foreach ($p in $_.Data.GetData([System.Windows.Forms.DataFormats]::FileDrop)) { Add-Item $p }
}
$form.Add_DragEnter($onDragEnter); $form.Add_DragDrop($onDrop)
$list.Add_DragEnter($onDragEnter); $list.Add_DragDrop($onDrop)

$addFiles.Add_Click({
    $d = New-Object System.Windows.Forms.OpenFileDialog
    $d.Multiselect = $true
    if ($d.ShowDialog($form) -eq 'OK') { foreach ($f in $d.FileNames) { Add-Item $f } }
})
$addFolder.Add_Click({
    $d = New-Object System.Windows.Forms.FolderBrowserDialog
    $d.ShowNewFolderButton = $false
    if ($d.ShowDialog($form) -eq 'OK') { Add-Item $d.SelectedPath }
})
$remove.Add_Click({
    foreach ($row in @($list.SelectedItems)) { if ($row -ne $script:job.Row) { $list.Items.Remove($row) } }
})

$browseButton.Add_Click({ Show-Browser })
$help.Add_Click({ Show-Help })

# Shows README.md with its Markdown marks removed.
function Show-Help {
    $win = New-Object System.Windows.Forms.Form
    $win.Text = 'Help'
    $win.ClientSize = New-Object System.Drawing.Size(640, 500)
    $win.MinimumSize = New-Object System.Drawing.Size(420, 300)
    $win.StartPosition = 'CenterParent'
    $win.Font = $form.Font
    $win.KeyPreview = $true
    $win.Add_KeyDown({ if ($_.KeyCode -eq 'Escape') { $this.Close() } })

    $text = New-Control RichTextBox 12 12 616 438 'Top,Bottom,Left,Right' '' $win
    $text.ReadOnly = $true
    $text.BackColor = [System.Drawing.SystemColors]::Window
    $text.BorderStyle = 'None'
    $close = New-Control Button 538 460 90 28 'Bottom,Right' 'Close' $win
    $close.DialogResult = 'Cancel'
    $win.CancelButton = $close

    $body = New-Object System.Drawing.Font('Segoe UI', 10)
    $heading = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Bold)
    foreach ($line in Get-Content (Join-Path $root 'README.md') -Encoding UTF8) {
        $isHeading = $line -match '^#+\s'
        $plain = $line -replace '^#+\s+', '' -replace '\[([^\]]+)\]\(([^)]+)\)', '$1: $2' -replace '\*\*|`', '' -replace '<|>', ''
        $text.SelectionFont = if ($isHeading) { $heading } else { $body }
        $text.AppendText($plain + "`n")
    }
    $text.Select(0, 0)
    $text.Add_LinkClicked({ if ($_.LinkText -like 'https://*') { Start-Process $_.LinkText } })
    $win.ActiveControl = $close
    [void]$win.ShowDialog($form)
    $win.Dispose()
}

# --- transfer ---
$script:job = $null
$script:busy = $false
$script:sending = $false
$script:cancelled = $false

function Set-Busy([bool]$on) {
    $script:sending = $on
    $send.Enabled = -not $on
    $cancel.Enabled = $on
    $deviceBox.Enabled = -not $on
    $destBox.Enabled = -not $on
}

function Complete-Queue([string]$message) {
    Set-Busy $false
    $script:job = $null
    $bar.Value = 0
    $status.Text = $message
    Write-Log $message
    if ($ExitWhenDone) { $form.Close() }
}

function Start-Push($row, [bool]$isRetry) {
    $tag = $row.Tag
    $remote = $settings.Destination + '/' + $tag.Leaf
    $row.SubItems[2].Text = if ($isRetry) { 'Retrying' } else { 'Sending' }
    $row.EnsureVisible()
    $run = Start-Adb ('-s {0} push "{1}" "{2}/"' -f $settings.Device, $tag.Path, $settings.Destination)
    $script:job = @{
        Row = $row; Remote = $remote; Push = $run; Poll = $null; Retry = $isRetry
        Started = Get-Date; NextPoll = (Get-Date).AddSeconds(1); Sent = [long]0
    }
    Write-Log ('Sending {0} -> {1}' -f $tag.Path, $remote)
}

function Start-Next {
    $row = $list.Items | Where-Object { $_.SubItems[2].Text -eq 'Waiting' } | Select-Object -First 1
    if (-not $row) {
        $failed = @($list.Items | Where-Object { $_.SubItems[2].Text -eq 'Failed' }).Count
        if ($failed) { Complete-Queue "Finished, $failed failed. Press Send to retry. Details in data\push.log." }
        else { Complete-Queue 'All done.' }
        return
    }
    if (-not (Test-Path -LiteralPath $row.Tag.Path)) { $row.SubItems[2].Text = 'Failed'; return }
    $remote = $settings.Destination + '/' + $row.Tag.Leaf
    if ((Invoke-Remote ('test -e ' + (Quote-Remote $remote))).Code -eq 0 -and -not $ExitWhenDone) {
        $answer = [System.Windows.Forms.MessageBox]::Show(
            "'$($row.Tag.Leaf)' is already on the onn. Overwrite it?", 'Remote ONN File Manager', 'YesNo', 'Question')
        if ($answer -ne 'Yes') { $row.SubItems[2].Text = 'Skipped'; return }
    }
    Start-Push $row $false
}

function Complete-Push {
    $j = $script:job
    $j.Push.Process.WaitForExit()
    $output = ($j.Push.Out.Result + $j.Push.Err.Result).Trim()
    $code = $j.Push.Process.ExitCode
    Write-Log "adb exit $code : $output"
    $script:job = $null
    if ($code -eq 0) {
        $there = Get-SizeSum (Invoke-Adb (Get-SizeCommand $j.Remote) 60).Text
        # A folder sent over an existing one can hold extra files, so only require enough bytes.
        if ($there -ge $j.Row.Tag.Size) {
            $j.Row.SubItems[2].Text = 'Done'
            return
        }
        Write-Log "Size mismatch: local $($j.Row.Tag.Size), onn $there"
    }
    if (-not $j.Retry) {
        # Restarting the adb server is what clears broken-pipe failures.
        $status.Text = 'Transfer failed, restarting adb and retrying...'
        Invoke-Adb 'kill-server' | Out-Null
        if (Connect-Device) { Start-Push $j.Row $true; return }
    }
    $j.Row.SubItems[2].Text = 'Failed'
}

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 250
$timer.Add_Tick({
    # Invoke-Adb pumps window events, so a tick can arrive while one is still running.
    if ($script:busy -or -not $script:sending) { return }
    $script:busy = $true
    try {
        $j = $script:job
        if (-not $j) { Start-Next; return }
        if ($j.Push.Process.HasExited) { Complete-Push; return }

        if ($j.Poll -and $j.Poll.Process.HasExited) {
            $j.Sent = Get-SizeSum $j.Poll.Out.Result
            $j.Poll = $null
            $j.NextPoll = (Get-Date).AddSeconds(2)
            $total = [Math]::Max([long]1, [long]$j.Row.Tag.Size)
            $fraction = [Math]::Min(1.0, $j.Sent / $total)
            $bar.Value = [int]($fraction * 1000)
            $seconds = ((Get-Date) - $j.Started).TotalSeconds
            $text = '{0}: {1} of {2} ({3:P0})' -f $j.Row.Tag.Leaf, (Format-Size $j.Sent), (Format-Size $total), $fraction
            if ($j.Sent -gt 0 -and $seconds -gt 3) {
                $rate = $j.Sent / $seconds
                $left = [TimeSpan]::FromSeconds([Math]::Max(0, ($total - $j.Sent) / $rate))
                $text += '  -  {0}/s, about {1}:{2:00} left' -f (Format-Size $rate), [int][Math]::Floor($left.TotalMinutes), $left.Seconds
            }
            $status.Text = $text
        } elseif (-not $j.Poll -and (Get-Date) -ge $j.NextPoll) {
            $j.Poll = Start-Adb (Get-SizeCommand $j.Remote).Substring(0)
        }
    } catch {
        Write-Log "Error: $_"
        Complete-Queue "Error: $_"
    } finally {
        $script:busy = $false
    }
})

$send.Add_Click({
    foreach ($row in $list.Items) {
        if ($row.SubItems[2].Text -in 'Failed', 'Cancelled', 'Skipped') { $row.SubItems[2].Text = 'Waiting' }
    }
    if (-not ($list.Items | Where-Object { $_.SubItems[2].Text -eq 'Waiting' })) { $status.Text = 'Nothing to send.'; return }

    $settings.Device = $deviceBox.Text.Trim()
    $settings.Destination = $destBox.Text.Trim().TrimEnd('/')
    if ($settings.Device -notmatch '^[\w.\-]+:\d+$' -or $settings.Destination -notmatch '^/(storage|sdcard)(/|$)' -or $settings.Destination -match '["$`\\]') {
        $status.Text = 'Address must look like 192.168.1.50:5555 (your onn address) and the folder must start with /storage/ or /sdcard.'
        return
    }
    $settings | ConvertTo-Json | Set-Content $settingsFile -Encoding UTF8

    $script:busy = $true
    $send.Enabled = $false
    $status.Text = 'Connecting...'
    try {
        if (-not (Connect-Device)) {
            $status.Text = "Can't reach the onn at $($settings.Device). Check it is on and network debugging is allowed."
        } elseif ((Invoke-Remote ('test -d ' + (Quote-Remote $settings.Destination))).Code -ne 0) {
            $status.Text = "That folder isn't on the onn. Check the USB drive is plugged in."
        } else {
            $script:cancelled = $false
            $bar.Value = 0
            Set-Busy $true
        }
    } finally {
        $script:busy = $false
        if (-not $script:sending) { $send.Enabled = $true }
    }
})

function Stop-Job {
    if ($script:job) {
        foreach ($run in $script:job.Push, $script:job.Poll) {
            if ($run -and -not $run.Process.HasExited) { $run.Process.Kill() }
        }
        $script:job.Row.SubItems[2].Text = 'Cancelled'
    }
}

$cancel.Add_Click({
    Stop-Job
    Complete-Queue 'Cancelled. A partial copy may remain on the onn; sending again overwrites it.'
})

$form.Add_FormClosing({
    if ($script:sending) {
        $answer = [System.Windows.Forms.MessageBox]::Show('A transfer is running. Stop it and close?', 'Remote ONN File Manager', 'YesNo', 'Warning')
        if ($answer -ne 'Yes') { $_.Cancel = $true; return }
        Stop-Job
        $script:sending = $false
    }
    $timer.Stop()
})

$form.Add_Shown({
    $form.WindowState = 'Normal'; $form.Activate()
    foreach ($p in $Paths) { Add-Item $p }
    $timer.Start()
    if ($AutoSend) { $send.PerformClick() }
    if ($Browse) { $browseButton.PerformClick() }
})

[void]$form.ShowDialog()
