# =============================================================================
#  UnAppX - AppX Package Removal Tool - User Guide
# =============================================================================
#  This tool allows you to remove (deprovision) Windows Store apps (AppX
#  packages) from your Windows system. It provides a graphical interface to
#  select packages for removal.
#
#  HOW IT WORKS:
#  - Lists all provisioned AppX packages on your system
#  - Lets you select which packages to remove via checkboxes
#  - Removes the selected packages for new user accounts (deprovision)
#
#  IMPORTANT NOTES:
#  - This script requires Administrator rights (it self-elevates via UAC)
#  - Removed packages can be reinstalled from the Microsoft Store later
#  - Some system apps may not be removable due to Windows protections
#  - Removing the provisioned package prevents it from being installed for
#    new user accounts. It may NOT uninstall the app from existing user
#    profiles. To remove from existing users, additional steps are required.
#
#  CREDITS:
#  - Dev : aefly
#  - Version : 1.1
#  - Source : https://github.com/aely/unappx
# =============================================================================


# Self-elevation
function Fail {
    param([string]$Message)
    Write-Host "[ERROR] $Message" -ForegroundColor Red
    Write-Host ""
    Read-Host "Press Enter to close" | Out-Null
    exit 1
}

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host "Not running as administrator. Attempting to self-elevate..." -ForegroundColor Yellow
    $scriptPath = $PSCommandPath
    if ($scriptPath) {
        # Run from a file: relaunch that same file
        $elevatedArgs = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$scriptPath`"")
    }
    else {
        # Run via 'irm ... | iex' (no file on disk): the elevated process downloads the script again
        $scriptUrl = 'https://raw.githubusercontent.com/aefly/unappx/main/src/script.ps1'
        $command = "irm '$scriptUrl' | iex"
        $encoded = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($command))
        $elevatedArgs = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-EncodedCommand", $encoded)
    }
    try {
        Start-Process -FilePath "powershell.exe" `
            -ArgumentList $elevatedArgs `
            -Verb RunAs -ErrorAction Stop
    }
    catch {
        Fail "Elevation failed or was declined: $($_.Exception.Message)"
    }
    exit 0
}

# Log directory and path
$logDir = Join-Path $env:ProgramData 'UnAppX\Logs'
New-Item -Path $logDir -ItemType Directory -Force | Out-Null
$logPath = Join-Path $logDir ("UnAppX_Log_{0}.txt" -f (Get-Date -Format 'yyyy-MM-dd_HH-mm-ss'))

# Logging functions
function Write-Log {
    param([string]$Message, [string]$Level = 'INFO')
    $ts = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    $line = "[$ts] [$Level] $Message"
    try {
        Add-Content -Path $logPath -Value $line -Encoding UTF8
    } catch {
        Write-Host "Failed to write log: $($_.Exception.Message)" -ForegroundColor Yellow
    }
    # Keep console feedback
    Write-Host $Message
}

function Write-LogException {
    param($ErrorRecord)
    $text = $ErrorRecord | Out-String
    try {
        Add-Content -Path $logPath -Value $text -Encoding UTF8
    } catch {
        Write-Host "Failed to write log: $($_.Exception.Message)" -ForegroundColor Yellow
    }
    Write-Host $text -ForegroundColor Red
}

try {
    Write-Host "--------------------------------------------" -ForegroundColor Blue
    Write-Host "     UnAppX - AppX Package Removal Tool     " -ForegroundColor Blue
    Write-Host "--------------------------------------------" -ForegroundColor Blue

    # Load required assemblies for GUI
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing

    # Verify required cmdlet exists
    if (-not (Get-Command Get-AppxProvisionedPackage -ErrorAction SilentlyContinue)) {
        [System.Windows.Forms.MessageBox]::Show(
            "Required cmdlet 'Get-AppxProvisionedPackage' not found. This script must run on Windows with the AppxProvisionedPackage cmdlets available.",
            "Cmdlet missing",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        )
        exit
    }

    # Request system restore point
    $restoreChoice = [System.Windows.Forms.MessageBox]::Show(
        "Do you want to create a System Restore Point before proceeding?`n`nThis is recommended in case you want to undo any changes later.",
        "System Restore Point",
        [System.Windows.Forms.MessageBoxButtons]::YesNo,
        [System.Windows.Forms.MessageBoxIcon]::Question
    )

    if ($restoreChoice -eq [System.Windows.Forms.DialogResult]::Yes) {
        try {
            if (Get-Command Checkpoint-Computer -ErrorAction SilentlyContinue) {
                Write-Log "Creating restore point (Checkpoint-Computer)..."
                Checkpoint-Computer -Description 'UnAppX restore point' -RestorePointType 'APPLICATION_INSTALL' -ErrorAction Stop
                Write-Log "Restore point created."
            } else {
                Write-Log "Creating restore point (WMI fallback)..."
                $sr = Get-WmiObject -Namespace 'root/default' -Class SystemRestore -ErrorAction Stop
                $sr.CreateRestorePoint('UnAppX restore point', 0, 100) | Out-Null
                Write-Log "Restore point created (WMI)."
            }
        } catch {
            Write-Log ("Restore point creation failed: {0}" -f $_.Exception.Message)
        }
    } else {
        Write-Log "Skipped restore point creation."
    }

    # Get all provisioned AppX packages
    $packages = @(Get-AppxProvisionedPackage -Online | Sort-Object DisplayName)

    if ($packages.Count -eq 0) {
        Write-Log "No provisioned AppX packages found."
        exit
    }

    # Enable visual styles for modern look
    [System.Windows.Forms.Application]::EnableVisualStyles()

    # Create the main form
    $form = New-Object System.Windows.Forms.Form
    $form.Text = "UnAppX - AppX Package Removal Tool"
    $form.Size = New-Object System.Drawing.Size(700, 730)
    $form.StartPosition = "CenterScreen"
    $form.FormBorderStyle = "FixedDialog"
    $form.MaximizeBox = $false
    $form.MinimizeBox = $false
    $form.BackColor = [System.Drawing.Color]::FromArgb(245, 245, 250)
    $form.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)

    # Create header panel
    $headerPanel = New-Object System.Windows.Forms.Panel
    $headerPanel.Location = New-Object System.Drawing.Point(0, 0)
    $headerPanel.Size = New-Object System.Drawing.Size(700, 70)
    $headerPanel.BackColor = [System.Drawing.Color]::FromArgb(0, 120, 215)
    $headerPanel.Dock = "Top"
    $form.Controls.Add($headerPanel)

    # Header title
    $headerTitle = New-Object System.Windows.Forms.Label
    $headerTitle.Text = "UnAppX - AppX Package Removal Tool"
    $headerTitle.Location = New-Object System.Drawing.Point(20, 12)
    $headerTitle.Size = New-Object System.Drawing.Size(400, 30)
    $headerTitle.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 16)
    $headerTitle.ForeColor = [System.Drawing.Color]::White
    $headerTitle.BackColor = [System.Drawing.Color]::Transparent
    $headerPanel.Controls.Add($headerTitle)

    # Header subtitle
    $headerSubtitle = New-Object System.Windows.Forms.Label
    $headerSubtitle.Text = "Select provisioned packages to remove (deprovision)"
    $headerSubtitle.Location = New-Object System.Drawing.Point(20, 42)
    $headerSubtitle.Size = New-Object System.Drawing.Size(420, 20)
    $headerSubtitle.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $headerSubtitle.ForeColor = [System.Drawing.Color]::FromArgb(200, 220, 255)
    $headerSubtitle.BackColor = [System.Drawing.Color]::Transparent
    $headerPanel.Controls.Add($headerSubtitle)

    # Create instruction label
    $instructionLabel = New-Object System.Windows.Forms.Label
    $instructionLabel.Text = "Check the provisioned packages you want to remove:"
    $instructionLabel.Location = New-Object System.Drawing.Point(20, 85)
    $instructionLabel.Size = New-Object System.Drawing.Size(660, 20)
    $instructionLabel.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 10)
    $instructionLabel.ForeColor = [System.Drawing.Color]::FromArgb(64, 64, 64)
    $form.Controls.Add($instructionLabel)

    # Create checkbox panel
    $checkboxContainer = New-Object System.Windows.Forms.Panel
    $checkboxContainer.Location = New-Object System.Drawing.Point(20, 115)
    $checkboxContainer.Size = New-Object System.Drawing.Size(640, 440)
    $checkboxContainer.BackColor = [System.Drawing.Color]::White
    $checkboxContainer.BorderStyle = "FixedSingle"
    $form.Controls.Add($checkboxContainer)

    # Create flow layout panel for checkboxes
    $checkboxPanel = New-Object System.Windows.Forms.FlowLayoutPanel
    $checkboxPanel.Location = New-Object System.Drawing.Point(5, 5)
    $checkboxPanel.Size = New-Object System.Drawing.Size(630, 430)
    $checkboxPanel.AutoScroll = $true
    $checkboxPanel.FlowDirection = "TopDown"
    $checkboxPanel.WrapContents = $false
    $checkboxPanel.BackColor = [System.Drawing.Color]::White
    $checkboxPanel.BorderStyle = "None"
    $checkboxContainer.Controls.Add($checkboxPanel)

    # Tooltip for additional package details
    $toolTip = New-Object System.Windows.Forms.ToolTip
    $toolTip.AutoPopDelay = 30000
    $toolTip.InitialDelay = 500
    $toolTip.ReshowDelay = 100
    $toolTip.ShowAlways = $true

    # Create checkboxes for each package
    $checkboxes = @()
    foreach ($pkg in $packages) {
        $cb = New-Object System.Windows.Forms.CheckBox
        $cb.Text = ($pkg.PackageName -split '_')[0]
        $cb.Size = New-Object System.Drawing.Size(600, 28)
        $cb.Tag = $pkg
        $cb.Font = New-Object System.Drawing.Font("Segoe UI", 9.5)
        $cb.ForeColor = [System.Drawing.Color]::FromArgb(48, 48, 48)
        $cb.BackColor = [System.Drawing.Color]::White
        $cb.Padding = New-Object System.Windows.Forms.Padding(5, 5, 5, 5)
        $cb.Margin = New-Object System.Windows.Forms.Padding(3, 2, 3, 2)
        $cb.FlatStyle = "Flat"

        # Add a tooltip that shows the package name (helps disambiguate)
        try {
            $displayPackageName = if ($pkg.PackageName) { $pkg.PackageName } else { $pkg.PackageFullName }
            $toolTip.SetToolTip($cb, ("PackageName: {0}" -f $displayPackageName))
        } catch { }

        $checkboxes += $cb
        $checkboxPanel.Controls.Add($cb)
    }

    # Create status bar panel
    $statusPanel = New-Object System.Windows.Forms.Panel
    $statusPanel.Location = New-Object System.Drawing.Point(20, 565)
    $statusPanel.Size = New-Object System.Drawing.Size(640, 35)
    $statusPanel.BackColor = [System.Drawing.Color]::FromArgb(240, 240, 245)
    $statusPanel.BorderStyle = "FixedSingle"
    $form.Controls.Add($statusPanel)

    # Selected count label
    $selectedLabel = New-Object System.Windows.Forms.Label
    $selectedLabel.Text = "Selected: 0 of $($packages.Count) packages"
    $selectedLabel.Location = New-Object System.Drawing.Point(10, 8)
    $selectedLabel.Size = New-Object System.Drawing.Size(300, 20)
    $selectedLabel.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 9.5)
    $selectedLabel.ForeColor = [System.Drawing.Color]::FromArgb(0, 120, 215)
    $statusPanel.Controls.Add($selectedLabel)

    # Select All button
    $selectAllBtn = New-Object System.Windows.Forms.Button
    $selectAllBtn.Text = "Select All"
    $selectAllBtn.Location = New-Object System.Drawing.Point(455, 5)
    $selectAllBtn.Size = New-Object System.Drawing.Size(85, 25)
    $selectAllBtn.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $selectAllBtn.FlatStyle = "Flat"
    $selectAllBtn.FlatAppearance.BorderSize = 1
    $selectAllBtn.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(0, 120, 215)
    $selectAllBtn.ForeColor = [System.Drawing.Color]::FromArgb(0, 120, 215)
    $selectAllBtn.BackColor = [System.Drawing.Color]::White
    $selectAllBtn.Cursor = "Hand"
    $statusPanel.Controls.Add($selectAllBtn)

    # Clear All button
    $clearAllBtn = New-Object System.Windows.Forms.Button
    $clearAllBtn.Text = "Clear All"
    $clearAllBtn.Location = New-Object System.Drawing.Point(550, 5)
    $clearAllBtn.Size = New-Object System.Drawing.Size(82, 25)
    $clearAllBtn.Font = New-Object System.Drawing.Font("Segoe UI", 9)
    $clearAllBtn.FlatStyle = "Flat"
    $clearAllBtn.FlatAppearance.BorderSize = 1
    $clearAllBtn.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(200, 200, 200)
    $clearAllBtn.ForeColor = [System.Drawing.Color]::FromArgb(96, 96, 96)
    $clearAllBtn.BackColor = [System.Drawing.Color]::White
    $clearAllBtn.Cursor = "Hand"
    $statusPanel.Controls.Add($clearAllBtn)

    # Create button panel
    $buttonPanel = New-Object System.Windows.Forms.Panel
    $buttonPanel.Location = New-Object System.Drawing.Point(20, 610)
    $buttonPanel.Size = New-Object System.Drawing.Size(640, 45)
    $form.Controls.Add($buttonPanel)

    # Remove button
    $removeBtn = New-Object System.Windows.Forms.Button
    $removeBtn.Text = "Remove Selected Packages"
    $removeBtn.Location = New-Object System.Drawing.Point(340, 5)
    $removeBtn.Size = New-Object System.Drawing.Size(180, 35)
    $removeBtn.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 10)
    $removeBtn.FlatStyle = "Flat"
    $removeBtn.FlatAppearance.BorderSize = 0
    $removeBtn.ForeColor = [System.Drawing.Color]::White
    $removeBtn.BackColor = [System.Drawing.Color]::FromArgb(0, 120, 215)
    $removeBtn.Cursor = "Hand"
    $removeBtn.DialogResult = [System.Windows.Forms.DialogResult]::OK
    $buttonPanel.Controls.Add($removeBtn)

    # Cancel button
    $cancelBtn = New-Object System.Windows.Forms.Button
    $cancelBtn.Text = "Cancel"
    $cancelBtn.Location = New-Object System.Drawing.Point(540, 5)
    $cancelBtn.Size = New-Object System.Drawing.Size(100, 35)
    $cancelBtn.Font = New-Object System.Drawing.Font("Segoe UI Semibold", 10)
    $cancelBtn.FlatStyle = "Flat"
    $cancelBtn.FlatAppearance.BorderSize = 2
    $cancelBtn.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(200, 50, 50)
    $cancelBtn.ForeColor = [System.Drawing.Color]::FromArgb(200, 50, 50)
    $cancelBtn.BackColor = [System.Drawing.Color]::White
    $cancelBtn.Cursor = "Hand"
    $cancelBtn.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $buttonPanel.Controls.Add($cancelBtn)

        # Footer
        $footerPanel = New-Object System.Windows.Forms.Panel
        $footerPanel.Location = New-Object System.Drawing.Point(0, 665)
        $footerPanel.Size = New-Object System.Drawing.Size(700, 35)
        $footerPanel.BackColor = [System.Drawing.Color]::FromArgb(240, 240, 245)
        $footerPanel.Dock = "Bottom"
        $form.Controls.Add($footerPanel)

        $infoLabel = New-Object System.Windows.Forms.Label
        $infoLabel.Text = "Version: 1.0  |  Dev:  aefly |"
        $infoLabel.Location = New-Object System.Drawing.Point(20, 8)

        $infoLabel.AutoSize = $true
        $infoLabel.Font = New-Object System.Drawing.Font("Segoe UI", 8.5)
        $infoLabel.ForeColor = [System.Drawing.Color]::FromArgb(128, 128, 128)
        $footerPanel.Controls.Add($infoLabel)

        $sourceLink = New-Object System.Windows.Forms.LinkLabel
        $sourceLink.Text = "Source"
        $sourceLink.Location = New-Object System.Drawing.Point(($infoLabel.Location.X + $infoLabel.PreferredSize.Width + 6), 8)
        $sourceLink.AutoSize = $true
        $sourceLink.Font = New-Object System.Drawing.Font("Segoe UI", 8.5)
        $sourceLink.LinkColor = [System.Drawing.Color]::FromArgb(0, 120, 215)
        $sourceLink.ActiveLinkColor = [System.Drawing.Color]::FromArgb(0, 90, 160)
        $sourceLink.BackColor = [System.Drawing.Color]::FromArgb(240, 240, 245)
        $sourceLink.Cursor = "Hand"
        # Attach the URL as LinkData
        $sourceLink.Links.Add(0, $sourceLink.Text.Length, "https://github.com/aely/unappx") | Out-Null
        $sourceLink.Add_LinkClicked({
            param($sender, $eventArgs)
            try {
                $uri = $eventArgs.Link.LinkData
                if ($uri) {
                    Start-Process $uri
                }
            } catch {
                Write-Log ("Failed to open link: {0}" -f $_.Exception.Message)
            }
        })
        $footerPanel.Controls.Add($sourceLink)

    $form.AcceptButton = $removeBtn
    $form.CancelButton = $cancelBtn

    # Update selected count function
    function Update-SelectedCount {
        $count = 0
        foreach ($cb in $checkboxes) {
            if ($cb.Checked) { $count++ }
        }
        $selectedLabel.Text = "Selected: $count of $($packages.Count) packages"

        # Enable/disable remove button based on selection
        if ($count -eq 0) {
            $removeBtn.BackColor = [System.Drawing.Color]::FromArgb(180, 180, 180)
            $removeBtn.Enabled = $false
        } else {
            $removeBtn.BackColor = [System.Drawing.Color]::FromArgb(0, 120, 215)
            $removeBtn.Enabled = $true
        }
    }

    # Add CheckedChanged event to all checkboxes
    foreach ($cb in $checkboxes) {
        $cb.Add_CheckedChanged({ Update-SelectedCount })
    }

    # Select All button click event (suspend layout to reduce flicker)
    $selectAllBtn.Add_Click({
        $checkboxPanel.SuspendLayout()
        foreach ($cb in $checkboxes) { $cb.Checked = $true }
        $checkboxPanel.ResumeLayout()
        Update-SelectedCount
    })

    # Clear All button click event
    $clearAllBtn.Add_Click({
        $checkboxPanel.SuspendLayout()
        foreach ($cb in $checkboxes) { $cb.Checked = $false }
        $checkboxPanel.ResumeLayout()
        Update-SelectedCount
    })

    # Initialize button state
    Update-SelectedCount

    # Show the form and confirmation loop
    while ($true) {
        $result = $form.ShowDialog()

        if ($result -ne [System.Windows.Forms.DialogResult]::OK) {
            Write-Log "Operation cancelled."
            exit
        }

        $selectedPackages = @($checkboxes | Where-Object { $_.Checked } | ForEach-Object { $_.Tag })

        if ($selectedPackages.Count -eq 0) {
            Write-Log "No packages selected. Exiting."
            exit
        }

        # Preview in console
        Write-Host ""
        Write-Host "You have selected the following provisioned packages for removal:" -ForegroundColor Cyan
        Write-Host "--------------------------------------------"
        foreach ($pkg in $selectedPackages) { Write-Host "  * $($pkg.DisplayName) [$($pkg.PackageName)]" }
        Write-Host "--------------------------------------------"

        # Confirm via MessageBox (clarify effect)
        $message = "You are about to remove $($selectedPackages.Count) provisioned package(s)." +
                   "`n`nThis removes the provisioned package and prevents it from being installed for new user accounts." +
                   "`nIt may NOT uninstall the app from existing user profiles. Continue?"

        $confirm = [System.Windows.Forms.MessageBox]::Show(
            $message,
            "Confirm Package Removal",
            [System.Windows.Forms.MessageBoxButtons]::YesNo,
            [System.Windows.Forms.MessageBoxIcon]::Warning
        )

        if ($confirm -eq [System.Windows.Forms.DialogResult]::Yes) { break }

        # No was clicked — loop back and reopen the form
        Write-Log "Confirmation declined, reopening selection window..."
    }

    # Verify remove cmdlet exists before attempting removal
    if (-not (Get-Command Remove-AppxProvisionedPackage -ErrorAction SilentlyContinue)) {
        [System.Windows.Forms.MessageBox]::Show(
            "Required cmdlet 'Remove-AppxProvisionedPackage' not found. Cannot remove provisioned packages on this system.",
            "Cmdlet missing",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Error
        )
        exit
    }

    # Remove selected packages
    $removedCount = 0
    foreach ($pkg in $selectedPackages) {
        try {
            Write-Host ""
            Write-Log "Removing: $($pkg.DisplayName) [$($pkg.PackageName)]"
            Remove-AppxProvisionedPackage -Online -PackageName $pkg.PackageName -ErrorAction Stop
            Write-Log "Removed successfully: $($pkg.PackageName)"
            $removedCount++
        }
        catch {
            $errMsg = "Failed to remove $($pkg.DisplayName): $($_.Exception.Message)"
            Write-Host $errMsg -ForegroundColor Red
            # Append detailed error to log
            Write-LogException $_
        }
    }

    Write-Host ""
    Write-Log "Done. Removed $removedCount of $($selectedPackages.Count) selected provisioned package(s)."



} finally {
    Write-Log "Script finished"
    Write-Host "Log saved to: $logPath" -ForegroundColor Cyan
}
