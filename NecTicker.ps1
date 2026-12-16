#Requires -Version 5.1
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

[object[]]$cards = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'nec-cards.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$focusSeconds = 25 * 60
$breakSeconds = 5 * 60
$script:isBreak = $false
$script:remaining = $focusSeconds
$script:deadline = $null
$script:nextCardAt = 0
$script:deck = [System.Collections.Generic.Queue[object]]::new()
$script:currentCard = $null
$script:hideCardAt = $null
$script:reviewingSaved = $false
$script:savedReferences = [System.Collections.Generic.HashSet[string]]::new()
$stateDirectory = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'NEC Ticker'
$statePath = Join-Path $stateDirectory 'settings.json'
$state = @{
    cadence = 0
    pinned = $true
    date = [DateTime]::Today.ToString('yyyy-MM-dd')
    completed = 0
    x = $null
    y = $null
}

if (Test-Path -LiteralPath $statePath -PathType Leaf) {
    try {
        $stored = Get-Content -LiteralPath $statePath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($stored.cadence -is [int] -and $stored.cadence -in 0..3) { $state.cadence = $stored.cadence }
        if ($stored.pinned -is [bool]) { $state.pinned = $stored.pinned }
        if ($stored.date -eq $state.date -and $stored.completed -is [int] -and $stored.completed -ge 0) {
            $state.completed = $stored.completed
        }
        if ($stored.x -is [int] -and $stored.y -is [int]) {
            $state.x = $stored.x
            $state.y = $stored.y
        }
        foreach ($card in $cards) {
            if ($card.reference -in $stored.saved) { [void]$script:savedReferences.Add($card.reference) }
        }
    } catch {
        Write-Verbose "Could not read saved settings. $($_.Exception.Message)"
    }
}

function Save-TickerState {
    $temporaryPath = "$statePath.tmp"
    try {
        [void][IO.Directory]::CreateDirectory($stateDirectory)
        $state.saved = @($script:savedReferences | Sort-Object)
        [IO.File]::WriteAllText($temporaryPath, (ConvertTo-Json -InputObject $state))
        if ([IO.File]::Exists($statePath)) {
            $backupPath = "$statePath.bak"
            [IO.File]::Replace($temporaryPath, $statePath, $backupPath)
            [IO.File]::Delete($backupPath)
        } else {
            [IO.File]::Move($temporaryPath, $statePath)
        }
        $form.Text = 'NEC Ticker'
    } catch {
        $form.Text = 'NEC Ticker | Local save unavailable'
        Write-Verbose "Could not save settings. $($_.Exception.Message)"
    }
}

# A monotonic clock keeps countdowns stable if the system clock changes or the UI is busy.
$clock = [Diagnostics.Stopwatch]::StartNew()

$background = [Drawing.ColorTranslator]::FromHtml('#101B22')
$surface = [Drawing.ColorTranslator]::FromHtml('#1D2D37')
$foreground = [Drawing.ColorTranslator]::FromHtml('#F3F8FA')
$muted = [Drawing.ColorTranslator]::FromHtml('#B7CCD7')
$accent = [Drawing.ColorTranslator]::FromHtml('#7FE3C2')
$breakAccent = [Drawing.ColorTranslator]::FromHtml('#A7D7FF')

function Add-TickerLabel {
    param($Parent, [string]$Text, [int]$X, [int]$Y, [int]$Width, [int]$Height, [int]$FontSize, $Color)
    $label = [Windows.Forms.Label]::new()
    $label.Location = [Drawing.Point]::new($X, $Y)
    $label.Size = [Drawing.Size]::new($Width, $Height)
    $label.Font = [Drawing.Font]::new('Segoe UI', $FontSize)
    $label.Text = $Text
    $label.ForeColor = $Color
    $Parent.Controls.Add($label)
    return $label
}

function Add-TickerButton {
    param($Parent, [string]$Text, [int]$X, [int]$Y, [int]$Width, [switch]$Primary)
    $button = [Windows.Forms.Button]::new()
    $button.Location = [Drawing.Point]::new($X, $Y)
    $button.Size = [Drawing.Size]::new($Width, 33)
    $button.Text = $Text
    $button.FlatStyle = 'Flat'
    $button.FlatAppearance.BorderSize = 0
    $button.BackColor = $surface
    $button.ForeColor = $foreground
    if ($Primary) {
        $button.BackColor = $accent
        $button.ForeColor = $background
    }
    $Parent.Controls.Add($button)
    return $button
}

$form = [Windows.Forms.Form]::new()
$form.Text = 'NEC Ticker'
$form.Font = [Drawing.Font]::new('Segoe UI', 9)
$form.AutoScaleMode = 'Dpi'
$form.AutoScaleDimensions = [Drawing.SizeF]::new(96, 96)
$form.ClientSize = [Drawing.Size]::new(350, 242)
$form.BackColor = $background
$form.ForeColor = $foreground
$form.FormBorderStyle = 'FixedSingle'
$form.MaximizeBox = $false
$form.TopMost = $state.pinned
$form.StartPosition = 'Manual'

$phaseLabel = Add-TickerLabel $form 'FOCUS SESSION' 16 13 170 22 10 $accent
$sessionLabel = Add-TickerLabel $form '' 190 13 143 22 9 $muted
$sessionLabel.TextAlign = 'TopRight'
$clockLabel = Add-TickerLabel $form '25:00' 12 32 320 72 39 $foreground
$clockLabel.AccessibleName = 'Time remaining'
$nextPhaseLabel = Add-TickerLabel $form '' 16 100 318 22 9 $muted
$progressTrack = [Windows.Forms.Panel]::new()
$progressTrack.Bounds = [Drawing.Rectangle]::new(16, 126, 318, 4)
$progressTrack.BackColor = $surface
$progressFill = [Windows.Forms.Panel]::new()
$progressFill.BackColor = $accent
$progressTrack.Controls.Add($progressFill)
$form.Controls.Add($progressTrack)
$start = Add-TickerButton $form 'Start focus' 16 136 134 -Primary
$reset = Add-TickerButton $form 'Reset' 158 136 70
$next = Add-TickerButton $form 'Show NEC card' 236 136 98

$cadenceLabel = Add-TickerLabel $form 'Show cards' 16 181 88 22 9 $muted
$cadence = [Windows.Forms.ComboBox]::new()
$cadence.Location = [Drawing.Point]::new(104, 178)
$cadence.Size = [Drawing.Size]::new(230, 26)
$cadence.DropDownStyle = 'DropDownList'
$cadence.AccessibleName = $cadenceLabel.Text
$cadence.Items.AddRange([object[]]@('At start of breaks', 'Every 10 focus minutes + breaks', 'Every 15 focus minutes + breaks', 'Only when I ask'))
$cadence.SelectedIndex = $state.cadence
$pin = [Windows.Forms.CheckBox]::new()
$pin.Text = 'Keep on top'
$pin.Checked = $state.pinned
$pin.Location = [Drawing.Point]::new(16, 207)
$pin.Size = [Drawing.Size]::new(145, 25)
$form.Controls.AddRange([Windows.Forms.Control[]]@($cadence, $pin))
$saved = Add-TickerButton $form '' 219 205 115
$saved.Height = 28

$cardPanel = [Windows.Forms.Panel]::new()
$cardPanel.Location = [Drawing.Point]::new(16, 242)
$cardPanel.Size = [Drawing.Size]::new(318, 228)
$cardPanel.BackColor = $surface
$cardPanel.Visible = $false
$form.Controls.Add($cardPanel)

$reference = Add-TickerLabel $cardPanel '' 13 10 292 22 10 $accent
$title = Add-TickerLabel $cardPanel '' 13 34 292 28 14 $foreground
$pointOne = Add-TickerLabel $cardPanel '' 13 70 292 44 10 $foreground
$pointTwo = Add-TickerLabel $cardPanel '' 13 119 292 53 10 $foreground
$source = Add-TickerButton $cardPanel 'Open source' 7 183 85
$saveCard = Add-TickerButton $cardPanel 'Save' 93 183 67
$browse = Add-TickerButton $cardPanel 'Next card' 161 183 75
$dismiss = Add-TickerButton $cardPanel 'Dismiss' 237 183 74
foreach ($button in @($source, $saveCard, $browse, $dismiss)) {
    $button.FlatAppearance.MouseOverBackColor = $background
}

# Use the card position and a hidden marker as the two DPI-scaled window heights.
$bottom = [Windows.Forms.Label]::new()
$bottom.Top = 486
$bottom.Visible = $false
$form.Controls.Add($bottom)

function Set-CardVisibility {
    param([bool]$Visible)
    $cardPanel.Visible = $Visible
    if ($Visible) {
        $form.ClientSize = [Drawing.Size]::new($form.ClientSize.Width, $bottom.Top)
        $area = [Windows.Forms.Screen]::FromControl($form).WorkingArea
        $form.Top = [Math]::Max($area.Top, [Math]::Min($form.Top, $area.Bottom - $form.Height))
    } else {
        $script:reviewingSaved = $false
        $script:hideCardAt = $null
        $form.ClientSize = [Drawing.Size]::new($form.ClientSize.Width, $cardPanel.Top)
    }
}

function Update-SavedControls {
    $saved.Text = "Saved cards ($($script:savedReferences.Count))"
    $saved.Enabled = $script:savedReferences.Count -gt 0
    $saveCard.Text = 'Save'
    if ($script:currentCard -and $script:savedReferences.Contains($script:currentCard.reference)) {
        $saveCard.Text = 'Unsave'
    }
    $browse.Enabled = -not $script:reviewingSaved -or $script:savedReferences.Count -gt 1
}

function Show-Card {
    param($Card, [switch]$Automatic)
    $script:currentCard = $Card
    $reference.Text = "2023 NEC  |  $($Card.reference)"
    if ($script:reviewingSaved) { $reference.Text += '  |  Saved' }
    $title.Text = $Card.title
    $pointOne.Text = "- $($Card.points[0])"
    $pointTwo.Text = "- $($Card.points[1])"
    $script:hideCardAt = $null
    if ($Automatic) { $script:hideCardAt = $clock.Elapsed.TotalSeconds + 45 }
    Update-SavedControls
    Set-CardVisibility $true
}

function Show-NextCard {
    param([switch]$Automatic)
    if ($Automatic) {
        if ($cadence.SelectedIndex -eq 3 -or $form.WindowState -eq 'Minimized') { return }
        if ($cardPanel.Visible) {
            $pointer = $cardPanel.PointToClient([Windows.Forms.Cursor]::Position)
            if ($null -eq $script:hideCardAt -or $cardPanel.ClientRectangle.Contains($pointer)) { return }
        }
    }

    $script:reviewingSaved = $false
    if ($script:deck.Count -eq 0) {
        $shuffled = @($cards | Get-Random -Count $cards.Count)
        if ($shuffled.Count -gt 1 -and $shuffled[0] -eq $script:currentCard) {
            $shuffled[0], $shuffled[1] = $shuffled[1], $shuffled[0]
        }
        foreach ($item in $shuffled) { $script:deck.Enqueue($item) }
    }
    Show-Card -Card ($script:deck.Dequeue()) -Automatic:$Automatic
}

function Show-SavedCard {
    param([switch]$Advance)
    $savedCards = @($cards | Where-Object { $script:savedReferences.Contains($_.reference) })
    if ($savedCards.Count -eq 0) {
        Set-CardVisibility $false
        Update-SavedControls
        return
    }
    $index = 0
    if ($Advance) {
        $index = ([Array]::IndexOf($savedCards, $script:currentCard) + 1) % $savedCards.Count
    }
    $script:reviewingSaved = $true
    Show-Card -Card $savedCards[$index]
}

function Get-CardInterval {
    return @(0, 600, 900, 0)[$cadence.SelectedIndex]
}

function Update-TimerDisplay {
    $seconds = [int][Math]::Ceiling($script:remaining)
    $clockLabel.Text = '{0:00}:{1:00}' -f [Math]::Floor($seconds / 60), ($seconds % 60)
    $sessionLabel.Text = "$($state.completed) done today"
    $phaseLabel.Text = 'FOCUS SESSION'
    $phaseLabel.ForeColor = $accent
    $nextPhaseLabel.Text = "Up next: $($breakSeconds / 60)-minute break (starts automatically)"
    $phaseDuration = $focusSeconds
    $reset.Text = 'Reset'
    if ($script:isBreak) {
        $phaseLabel.Text = 'SHORT BREAK'
        $phaseLabel.ForeColor = $breakAccent
        $nextPhaseLabel.Text = 'Start focus when you are ready after the break.'
        $phaseDuration = $breakSeconds
        $reset.Text = 'End break'
    }
    $progressFill.BackColor = $phaseLabel.ForeColor
    $progressFill.Size = [Drawing.Size]::new(
        [int]($progressTrack.ClientSize.Width * (1 - $script:remaining / $phaseDuration)),
        $progressTrack.ClientSize.Height
    )
    if ($null -ne $script:deadline) {
        $start.Text = 'Pause'
    } elseif ($script:isBreak) {
        $start.Text = 'Resume break'
    } elseif ($script:remaining -lt $focusSeconds) {
        $start.Text = 'Resume focus'
    } else {
        $start.Text = 'Start focus'
    }
}

function Update-Timer {
    if ($null -eq $script:deadline) { return }

    $script:remaining = [Math]::Max(0.0, $script:deadline - $clock.Elapsed.TotalSeconds)
    if ($script:remaining -eq 0) {
        if ($script:isBreak) {
            $script:isBreak = $false
            $script:remaining = $focusSeconds
            $script:deadline = $null
        } else {
            $state.completed++
            Save-TickerState
            $script:isBreak = $true
            $script:remaining = $breakSeconds
            $script:deadline = $clock.Elapsed.TotalSeconds + $breakSeconds
            Show-NextCard -Automatic
        }
        $script:nextCardAt = Get-CardInterval
    } elseif (-not $script:isBreak -and $script:nextCardAt -gt 0 -and ($focusSeconds - $script:remaining) -ge $script:nextCardAt) {
        $interval = Get-CardInterval
        $script:nextCardAt = ([Math]::Floor(($focusSeconds - $script:remaining) / $interval) + 1) * $interval
        Show-NextCard -Automatic
    }
    Update-TimerDisplay
}

$start.Add_Click({
    if ($null -eq $script:deadline) {
        $script:deadline = $clock.Elapsed.TotalSeconds + $script:remaining
    } else {
        $activeDeadline = $script:deadline
        Update-Timer
        if ($script:deadline -eq $activeDeadline) { $script:deadline = $null }
    }
    Update-TimerDisplay
})
$reset.Add_Click({
    $script:deadline = $null
    $script:isBreak = $false
    $script:remaining = $focusSeconds
    $script:nextCardAt = Get-CardInterval
    Update-TimerDisplay
})
$cadence.Add_SelectedIndexChanged({
    $interval = Get-CardInterval
    $script:nextCardAt = 0
    if ($interval -gt 0) {
        $elapsed = 0
        if (-not $script:isBreak) { $elapsed = $focusSeconds - $script:remaining }
        $script:nextCardAt = ([Math]::Floor($elapsed / $interval) + 1) * $interval
    }
    $state.cadence = $cadence.SelectedIndex
    Save-TickerState
})
$pin.Add_CheckedChanged({
    $form.TopMost = $pin.Checked
    $state.pinned = $pin.Checked
    Save-TickerState
})
$next.Add_Click({ Show-NextCard })
$saved.Add_Click({ Show-SavedCard })
$saveCard.Add_Click({
    if (-not $script:savedReferences.Add($script:currentCard.reference)) {
        [void]$script:savedReferences.Remove($script:currentCard.reference)
        if ($script:reviewingSaved) { Show-SavedCard }
    }
    $script:hideCardAt = $null
    Update-SavedControls
    Save-TickerState
})
$browse.Add_Click({
    if ($script:reviewingSaved) { Show-SavedCard -Advance } else { Show-NextCard }
})
$dismiss.Add_Click({ Set-CardVisibility $false })
$source.Add_Click({ Start-Process -FilePath $script:currentCard.source })

$timer = [Windows.Forms.Timer]::new()
$timer.Interval = 200
$timer.Add_Tick({
    $today = [DateTime]::Today.ToString('yyyy-MM-dd')
    if ($state.date -ne $today) {
        $state.date = $today
        $state.completed = 0
        Update-TimerDisplay
        Save-TickerState
    }
    Update-Timer
    if ($null -ne $script:hideCardAt -and $clock.Elapsed.TotalSeconds -ge $script:hideCardAt) {
        $pointer = $cardPanel.PointToClient([Windows.Forms.Cursor]::Position)
        if (-not $cardPanel.ClientRectangle.Contains($pointer)) { Set-CardVisibility $false }
    }
})
$form.Add_Shown({
    $area = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $form.Location = [Drawing.Point]::new($area.Right - $form.Width - 16, $area.Top + 16)
    if ($null -ne $state.x -and $null -ne $state.y) {
        $location = [Drawing.Point]::new($state.x, $state.y)
        $screen = [Windows.Forms.Screen]::FromPoint($location).WorkingArea
        if ($screen.Contains($location)) {
            $form.Location = [Drawing.Point]::new(
                [Math]::Max($screen.Left, [Math]::Min($location.X, $screen.Right - $form.Width)),
                [Math]::Max($screen.Top, [Math]::Min($location.Y, $screen.Bottom - $form.Height))
            )
        }
    }
    $script:nextCardAt = Get-CardInterval
    Update-TimerDisplay
    Update-SavedControls
    $timer.Start()
})
$form.Add_FormClosing({
    if ($form.WindowState -eq 'Normal') {
        $state.x = $form.Left
        $state.y = $form.Top
    }
    Save-TickerState
})

$firstInstance = $false
$instance = [Threading.Mutex]::new($true, 'Local\NecTicker', [ref]$firstInstance)
try {
    if ($firstInstance) {
        [Windows.Forms.Application]::Run($form)
    } else {
        [void][Windows.Forms.MessageBox]::Show('NEC Ticker is already running.', 'NEC Ticker')
    }
} finally {
    if ($firstInstance) { $instance.ReleaseMutex() }
    $instance.Dispose()
    $timer.Dispose()
    $form.Dispose()
}
