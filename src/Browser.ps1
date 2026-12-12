# The "Browse onn" window. Keep this file ASCII.

function Show-Browser {
    $win = New-Object System.Windows.Forms.Form
    $win.Text = 'Browse onn'
    $win.ClientSize = New-Object System.Drawing.Size(720, 500)
    $win.MinimumSize = New-Object System.Drawing.Size(640, 380)
    $win.StartPosition = 'CenterParent'
    $win.Font = $form.Font
    $win.KeyPreview = $true

    $up = New-Control Button 12 11 80 26 'Top,Left' 'Up folder' $win
    $usb = New-Control Button 98 11 80 26 'Top,Left' 'USB drive' $win
    $internal = New-Control Button 184 11 80 26 'Top,Left' 'Internal' $win
    $pathBox = New-Control TextBox 272 13 350 23 'Top,Left,Right' '' $win
    $refresh = New-Control Button 630 11 78 26 'Top,Right' 'Refresh' $win

    $view = New-Control ListView 12 46 696 380 'Top,Bottom,Left,Right' '' $win
    $view.View = 'Details'
    $view.FullRowSelect = $true
    $view.HideSelection = $false
    [void]$view.Columns.Add('Name', 360)
    [void]$view.Columns.Add('Type', 70)
    [void]$view.Columns.Add('Size', 90, 'Right')
    [void]$view.Columns.Add('Modified', 140)

    $delete = New-Control Button 12 434 90 28 'Bottom,Left' 'Delete...' $win
    $sizes = New-Control Button 108 434 120 28 'Bottom,Left' 'Folder sizes' $win
    $useHere = New-Control Button 548 434 160 28 'Bottom,Right' 'Send to this folder' $win
    $info = New-Control Label 12 470 696 22 'Bottom,Left,Right' '' $win

    $state = @{ Path = ''; Busy = $false }

    # Runs one operation at a time: adb calls pump window events, so clicks can arrive mid-way.
    $guard = {
        param([scriptblock]$work)
        if ($state.Busy) { return }
        $state.Busy = $true
        $win.UseWaitCursor = $true
        try { & $work }
        catch { $info.Text = "Error: $_"; Write-Log "Browser error: $_" }
        finally { $state.Busy = $false; $win.UseWaitCursor = $false }
    }

    $load = {
        param([string]$path)
        $path = $path.Trim()
        if ($path -ne '/') { $path = $path.TrimEnd('/') }
        $info.Text = 'Loading...'
        $result = if ($path -eq '/storage') { Get-TopLevel } else { Get-RemoteList $path }
        if (-not $result.Ok) {
            $info.Text = "Can't open $path. Check the onn is on and the folder exists."
            $pathBox.Text = $state.Path
            return
        }
        $state.Path = $path
        $pathBox.Text = $path
        $view.BeginUpdate()
        $view.Items.Clear()
        foreach ($item in $result.Items) {
            $row = New-Object System.Windows.Forms.ListViewItem($item.Name)
            $type = if ($item.IsFolder) { 'Folder' } elseif ($item.IsLink) { 'Link' } else { 'File' }
            [void]$row.SubItems.Add($type)
            [void]$row.SubItems.Add($(if ($item.IsFolder -or $item.IsLink) { '' } else { Format-Size $item.Size }))
            [void]$row.SubItems.Add($(if ($item.Modified) { $item.Modified.ToString('yyyy-MM-dd HH:mm') } else { '' }))
            $row.Tag = $item
            if ($item.IsFolder) { $row.Font = New-Object System.Drawing.Font($view.Font, [System.Drawing.FontStyle]::Bold) }
            [void]$view.Items.Add($row)
        }
        $view.EndUpdate()
        $text = '{0} item(s)' -f $result.Items.Count
        $df = (Invoke-Remote ('df -k ' + (Quote-Remote ($path + '/')))).Text -split "`r?`n"
        $cols = $df[-1] -split '\s+'
        if ($path -match '^/(storage/|sdcard)' -and $cols.Count -ge 4 -and $cols[3] -match '^\d+$') {
            $text += '   -   {0} free of {1}' -f (Format-Size ([long]$cols[3] * 1KB)), (Format-Size ([long]$cols[1] * 1KB))
        }
        $info.Text = $text
    }

    $open = {
        if ($view.SelectedItems.Count -ne 1) { return }
        $item = $view.SelectedItems[0].Tag
        if ($item.IsFolder -or $item.IsLink) { & $guard { & $load $item.Path } }
    }

    $measure = {
        & $guard {
            $folders = @($view.Items | Where-Object { $_.Tag.IsFolder })
            $n = 0
            foreach ($row in $folders) {
                if (-not $win.Visible) { return }
                $n++
                $info.Text = "Measuring folder $n of $($folders.Count)..."
                $out = (Invoke-Remote ('du -sk ' + (Quote-Remote ($row.Tag.Path + '/')) + ' 2>/dev/null') 120).Text
                if ($out -match '^(\d+)\s') { $row.SubItems[2].Text = Format-Size ([long]$Matches[1] * 1KB) }
            }
            $info.Text = "Measured $($folders.Count) folder(s)."
        }
    }

    $remove_ = {
        & $guard {
            $rows = @($view.SelectedItems)
            if (-not $rows.Count) { $info.Text = 'Select what to delete first.'; return }
            if ($script:sending) { $info.Text = "Can't delete while files are being sent."; return }
            $blocked = @($rows | Where-Object { -not (Test-CanDelete $_.Tag.Path) })
            if ($blocked.Count) { $info.Text = "'$($blocked[0].Text)' is protected and can't be deleted here."; return }

            $info.Text = 'Checking sizes...'
            $lines = foreach ($row in $rows) {
                if ($row.Tag.IsFolder) {
                    $q = Quote-Remote $row.Tag.Path
                    $count = (Invoke-Remote "find $q -type f 2>/dev/null | wc -l" 120).Text.Trim()
                    $kb = (Invoke-Remote "du -sk $q 2>/dev/null" 120).Text
                    $size = if ($kb -match '^(\d+)\s') { Format-Size ([long]$Matches[1] * 1KB) } else { 'size unknown' }
                    "$($row.Text)\  (folder, $count files, $size)"
                } else {
                    "$($row.Text)  ($(Format-Size $row.Tag.Size))"
                }
            }
            $shown = @($lines | Select-Object -First 12)
            if ($rows.Count -gt 12) { $shown += "...and $($rows.Count - 12) more" }
            $message = "Permanently delete from $($state.Path)?`n`n$($shown -join "`n")`n`nThis can't be undone."
            $answer = [System.Windows.Forms.MessageBox]::Show($win, $message, 'Delete from onn', 'YesNo', 'Warning', 'Button2')
            if ($answer -ne 'Yes') { $info.Text = 'Nothing deleted.'; return }

            $failed = 0
            foreach ($row in $rows) {
                $info.Text = "Deleting $($row.Text)..."
                $ok = Remove-RemoteItem $row.Tag.Path
                Write-Log ('{0} {1}' -f $(if ($ok) { 'Deleted' } else { 'FAILED to delete' }), $row.Tag.Path)
                if (-not $ok) { $failed++ }
            }
            & $load $state.Path
            if ($failed) { $info.Text = "$failed item(s) could not be deleted." }
        }
    }

    $up.Add_Click({ & $guard {
        if ($state.Path -eq '/storage') { return }
        # Internal storage and drives sit directly under the top level.
        if ($state.Path -match '^(/sdcard|/storage/emulated/0|/storage/[^/]+)$') { & $load '/storage' }
        elseif ($state.Path -match '^(.+)/[^/]+$') { & $load $Matches[1] }
        else { & $load '/storage' }
    } })
    $usb.Add_Click({ & $guard {
        $found = Get-UsbDrives
        if (-not $found.Ok) { $info.Text = "Can't reach the onn. Check it is on."; return }
        if (-not $found.Drives.Count) {
            [void][System.Windows.Forms.MessageBox]::Show($win, "No USB drive found.`n`nConnect a drive to the onn, then try again.", 'USB drive', 'OK', 'Information')
            return
        }
        if ($found.Drives.Count -eq 1) { & $load $found.Drives[0].Path } else { & $load '/storage' }
    } })
    $internal.Add_Click({ & $guard { & $load '/sdcard' } })
    $refresh.Add_Click({ & $guard { & $load $pathBox.Text } })
    $pathBox.Add_KeyDown({ if ($_.KeyCode -eq 'Return') { $_.SuppressKeyPress = $true; & $guard { & $load $pathBox.Text } } })
    $view.Add_DoubleClick($open)
    $view.Add_KeyDown({
        if ($_.KeyCode -eq 'Return') { & $open }
        elseif ($_.KeyCode -eq 'Delete') { & $remove_ }
        elseif ($_.KeyCode -eq 'Back') { $up.PerformClick() }
    })
    $win.Add_KeyDown({ if ($_.KeyCode -eq 'F5') { $refresh.PerformClick() } })
    $delete.Add_Click($remove_)
    $sizes.Add_Click($measure)
    $useHere.Add_Click({
        if ($script:sending) { $info.Text = "Can't change the folder while files are being sent."; return }
        if ($state.Path -notmatch '^/(storage/[^/]+|sdcard)(/|$)' -or $state.Path -match '["$`\\]') {
            $info.Text = 'Files cannot be sent to this folder.'; return
        }
        $destBox.Text = $state.Path
        $settings.Destination = $state.Path
        $settings | ConvertTo-Json | Set-Content $settingsFile -Encoding UTF8
        $win.Close()
    })

    $win.Add_Shown({
        & $guard {
            $settings.Device = $deviceBox.Text.Trim()
            if (-not $settings.Device) { $info.Text = 'Enter your onn address in the main window first.'; return }
            $info.Text = 'Connecting...'
            if (-not (Connect-Device)) { $info.Text = "Can't reach the onn at $($settings.Device)."; return }
            & $load $destBox.Text
            if (-not $state.Path) { & $load '/storage' }
        }
    })

    [void]$win.ShowDialog($form)
    $win.Dispose()
}
