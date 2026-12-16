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
$script:completed = 0
$script:deck = [System.Collections.Generic.Queue[object]]::new()
$script:currentCard = $null
$script:hideCardAt = $null

$background = [Drawing.ColorTranslator]::FromHtml('#101B22')
$surface = [Drawing.ColorTranslator]::FromHtml('#1D2D37')
$foreground = [Drawing.ColorTranslator]::FromHtml('#F3F8FA')
$muted = [Drawing.ColorTranslator]::FromHtml('#B7CCD7')
$accent = [Drawing.ColorTranslator]::FromHtml('#7FE3C2')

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
$form.ClientSize = [Drawing.Size]::new(350, 218)
$form.BackColor = $background
$form.ForeColor = $foreground
$form.FormBorderStyle = 'FixedSingle'
$form.MaximizeBox = $false
$form.TopMost = $true
$form.StartPosition = 'Manual'

$phaseLabel = Add-TickerLabel $form 'FOCUS SESSION' 16 13 170 22 10 $accent
$sessionLabel = Add-TickerLabel $form '0 completed' 205 13 128 22 9 $muted
$sessionLabel.TextAlign = 'TopRight'
$clockLabel = Add-TickerLabel $form '25:00' 12 32 320 72 39 $foreground
$clockLabel.AccessibleName = 'Time remaining'
$start = Add-TickerButton $form 'Start focus' 16 112 134 -Primary
$reset = Add-TickerButton $form 'Reset' 158 112 70
$next = Add-TickerButton $form 'Show NEC card' 236 112 98

$cadenceLabel = Add-TickerLabel $form 'Show cards' 16 157 88 22 9 $muted
$cadence = [Windows.Forms.ComboBox]::new()
$cadence.Location = [Drawing.Point]::new(104, 154)
$cadence.Size = [Drawing.Size]::new(230, 26)
$cadence.DropDownStyle = 'DropDownList'
$cadence.AccessibleName = $cadenceLabel.Text
$cadence.Items.AddRange([object[]]@('At start of breaks', 'Every 10 focus minutes + breaks', 'Every 15 focus minutes + breaks'))
$cadence.SelectedIndex = 0
$pin = [Windows.Forms.CheckBox]::new()
$pin.Text = 'Keep on top'
$pin.Checked = $true
$pin.Location = [Drawing.Point]::new(16, 183)
$pin.Size = [Drawing.Size]::new(145, 25)
$form.Controls.AddRange([Windows.Forms.Control[]]@($cadence, $pin))

$cardPanel = [Windows.Forms.Panel]::new()
$cardPanel.Location = [Drawing.Point]::new(16, 218)
$cardPanel.Size = [Drawing.Size]::new(318, 228)
$cardPanel.BackColor = $surface
$cardPanel.Visible = $false
$form.Controls.Add($cardPanel)

$reference = Add-TickerLabel $cardPanel '' 13 10 292 22 10 $accent
$title = Add-TickerLabel $cardPanel '' 13 34 292 28 14 $foreground
$pointOne = Add-TickerLabel $cardPanel '' 13 70 292 44 10 $foreground
$pointTwo = Add-TickerLabel $cardPanel '' 13 119 292 53 10 $foreground
$source = Add-TickerButton $cardPanel 'Open source' 7 183 98
$browse = Add-TickerButton $cardPanel 'Next card' 106 183 90
$dismiss = Add-TickerButton $cardPanel 'Dismiss' 214 183 90
$browse.FlatAppearance.MouseOverBackColor = $background
$source.FlatAppearance.MouseOverBackColor = $background
$dismiss.FlatAppearance.MouseOverBackColor = $background

# Use the card position and a hidden marker as the two DPI-scaled window heights.
$bottom = [Windows.Forms.Label]::new()
$bottom.Top = 462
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
        $script:hideCardAt = $null
        $form.ClientSize = [Drawing.Size]::new($form.ClientSize.Width, $cardPanel.Top)
    }
}

function Show-NextCard {
    param([switch]$Automatic)
    if ($script:deck.Count -eq 0) {
        $shuffled = @($cards | Get-Random -Count $cards.Count)
        if ($shuffled[0] -eq $script:currentCard) {
            $shuffled[0], $shuffled[1] = $shuffled[1], $shuffled[0]
        }
        foreach ($item in $shuffled) { $script:deck.Enqueue($item) }
    }

    $script:currentCard = $script:deck.Dequeue()
    $reference.Text = "2023 NEC  |  $($script:currentCard.reference)"
    $title.Text = $script:currentCard.title
    $pointOne.Text = "- $($script:currentCard.points[0])"
    $pointTwo.Text = "- $($script:currentCard.points[1])"
    $script:hideCardAt = $null
    if ($Automatic) { $script:hideCardAt = [DateTime]::UtcNow.AddSeconds(45) }
    Set-CardVisibility $true
}

# A monotonic clock keeps countdowns stable if the system clock changes or the UI is busy.
$clock = [Diagnostics.Stopwatch]::StartNew()

function Get-CardInterval {
    return @(0, 600, 900)[$cadence.SelectedIndex]
}

function Update-TimerDisplay {
    $seconds = [int][Math]::Ceiling($script:remaining)
    $clockLabel.Text = '{0:00}:{1:00}' -f [Math]::Floor($seconds / 60), ($seconds % 60)
    $sessionLabel.Text = "$($script:completed) completed"
    $phaseLabel.Text = 'FOCUS SESSION'
    if ($script:isBreak) { $phaseLabel.Text = 'SHORT BREAK' }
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
            $script:completed++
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
        Update-Timer
        $script:deadline = $null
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
})
$pin.Add_CheckedChanged({ $form.TopMost = $pin.Checked })
$next.Add_Click({ Show-NextCard })
$browse.Add_Click({ Show-NextCard })
$dismiss.Add_Click({ Set-CardVisibility $false })
$source.Add_Click({ Start-Process -FilePath $script:currentCard.source })

$timer = [Windows.Forms.Timer]::new()
$timer.Interval = 200
$timer.Add_Tick({
    Update-Timer
    if ($null -ne $script:hideCardAt -and [DateTime]::UtcNow -ge $script:hideCardAt) {
        $pointer = $cardPanel.PointToClient([Windows.Forms.Cursor]::Position)
        if (-not $cardPanel.ClientRectangle.Contains($pointer)) { Set-CardVisibility $false }
    }
})
$form.Add_Shown({
    $area = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $form.Location = [Drawing.Point]::new($area.Right - $form.Width - 16, $area.Top + 16)
    $timer.Start()
})

try {
    [Windows.Forms.Application]::Run($form)
} finally {
    $timer.Dispose()
    $form.Dispose()
}
