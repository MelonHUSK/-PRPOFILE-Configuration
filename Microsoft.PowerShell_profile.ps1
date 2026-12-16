# Load machine-specific values from a gitignored data file
$ProfileSecretsPath = Join-Path $PSScriptRoot 'secrets.psd1'
$ProfileSecrets = if (Test-Path $ProfileSecretsPath) { Import-PowerShellDataFile $ProfileSecretsPath } else { @{} }

fastfetch
Write-Output "Happy coding!"
Write-Output "On directory: $(pwd)"

function profile { nvim $PROFILE }

function edit-profile { nvim $PROFILE }

function wezterm-config { nvim "$env:USERPROFILE\.config\wezterm\wezterm.lua" }

function reset {
    Write-Host "$([char]27)c" -NoNewline
    [Console]::CursorVisible = $true
}

# Launch VM and ssh into rover
function connect-rvr {
    param([string]$RemoteDir = "/home/rover")

    $vmxPath = "$([Environment]::GetFolderPath('MyDocuments'))\Rover VM 2026 Humble - Windows Linux\Rover VM 2026 Humble - Windows Linux.vmx"
    $vmrun = "C:\Program Files (x86)\VMware\VMware Workstation\vmrun.exe"
    $code = "$env:LOCALAPPDATA\Programs\Microsoft VS Code\Code.exe"
    $ip = $ProfileSecrets.RoverVmIp
    if (-not $ip) {
        Write-Error "RoverVmIp not set. Copy secrets.example.psd1 to secrets.psd1 next to your profile and fill it in."
        return
    }
    $Host.PrivateData.ProgressBackgroundColor = "DarkMagenta"

    # 1. Start the VM if it isn't already running
    $runningVMs = & $vmrun list
    if ($runningVMs -notcontains $vmxPath) {
        Write-Host "Starting Rover VM..." -ForegroundColor Cyan
        & $vmrun start $vmxPath nogui
    }

    # 2. Wait for the SSH port (22) to accept connections
    Write-Host "Waiting for SSH to become available..." -ForegroundColor Yellow
    while (-not (Test-NetConnection -ComputerName $ip -Port 22 -InformationLevel Quiet -WarningAction SilentlyContinue)) {
        Start-Sleep -Seconds 2
    }

    # 3. Open VS Code on the VM, then minimize it from a background job
    Write-Host "Opening VS Code (minimized)..." -ForegroundColor Magenta
    $env:ELECTRON_NO_ATTACH_CONSOLE = "1"
    Start-Process $code -ArgumentList "--remote", "ssh-remote+rover@$ip", $RemoteDir
    Remove-Item Env:ELECTRON_NO_ATTACH_CONSOLE

    Start-Job -ArgumentList $ip -ScriptBlock {
        param($ip)
        Add-Type @"
	using System; using System.Text; using System.Runtime.InteropServices;
	public static class Win {
		public delegate bool EnumProc(IntPtr h, IntPtr l);
		[DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr l);
		[DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
		[DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
		[DllImport("user32.dll")] static extern bool ShowWindowAsync(IntPtr h, int cmd);
		public static bool Minimize(string a, string b) {
			bool found = false;
			EnumWindows((h, l) => {
				if (!IsWindowVisible(h)) return true;
				var sb = new StringBuilder(512);
				GetWindowText(h, sb, 512);
				string t = sb.ToString();
				if (t.Contains(a) && t.Contains(b)) { ShowWindowAsync(h, 6); found = true; } // 6 = SW_MINIMIZE
					return true;
					}, IntPtr.Zero);
			return found;
			}
		}
"@
        for ($i = 0; $i -lt 60; $i++) {
            if ([Win]::Minimize($ip, "Visual Studio Code")) { break }
            Start-Sleep -Milliseconds 10
        }
    } | Out-Null

    # 4. Connect via SSH in this terminal
    Write-Host "Connecting..." -ForegroundColor Green
    ssh rover@$ip
}

# SSH into the Raspberry Pi
function connect-pi {
    $ip = $ProfileSecrets.PiIp
    if (-not $ip) {
        Write-Error "PiIp not set. Add it to secrets.psd1 next to your profile (see secrets.example.psd1)."
        return
    }
    ssh "alarm@$ip" @args
}

# Remember the last directory across sessions.
# The prompt saves $PWD to a file whenever it changes; `cdlast` jumps to the
# directory the previous session was in. It is read once here, at startup,
# because this session's first prompt overwrites the file with its own folder.
$LastDirFile = Join-Path $env:LOCALAPPDATA 'pwsh-lastdir.txt'
$LastSessionDir = if (Test-Path $LastDirFile) { (Get-Content $LastDirFile -Raw).Trim() }

$OriginalPrompt = $function:prompt
$global:LastSavedDir = $null
function prompt {
    $here = $ExecutionContext.SessionState.Path.CurrentFileSystemLocation.Path
    if ($here -and $here -ne $global:LastSavedDir) {
        try { [IO.File]::WriteAllText($LastDirFile, $here); $global:LastSavedDir = $here } catch {}
    }
    & $OriginalPrompt
}

function cdlast {
    if ($LastSessionDir -and (Test-Path $LastSessionDir)) {
        Set-Location $LastSessionDir
    } else {
        Write-Warning "No saved directory from a previous session."
    }
}

function cdd { Set-Location ([Environment]::GetFolderPath('Desktop')) }

function cdcodebase { 
    cdd
    Set-Location "Codebase"
    Write-Output "$(pwd)" 
}

function spotify { 
    Start-Process "$env:APPDATA\Spotify\Spotify.exe" -ArgumentList "--minimized"
    & spotatui.exe
}

function get-publicip { (Invoke-RestMethod -Uri "https://ipify.org").ip }

# Pomodoro timer
function pomodoro {
    param (
        [int]$WorkMinutes = 25,
        [int]$BreakMinutes = 5,
        [int]$LongBreakMinutes = 15,
        [int]$CyclesBeforeLongBreak = 4,
        [int]$Loops = 4
    )

    function Invoke-Timer ($Minutes, $Label) {
        $Host.PrivateData.ProgressBackgroundColor = "DarkMagenta"
        $Host.PrivateData.ProgressForegroundColor = "Cyan"
        $TotalSeconds = $Minutes * 60

        for ($i = $TotalSeconds; $i -gt 0; $i--) {
            $TimeSpan = [TimeSpan]::FromSeconds($i)
            $Formatted = "{0:mm\:ss}" -f $TimeSpan
            $Percent = (($TotalSeconds - $i) / $TotalSeconds) * 100
            Write-Progress -Activity "Pomodoro: $Label" -Status "Time Remaining: $Formatted" -PercentComplete $Percent
            Start-Sleep -Seconds 1
        }

        Write-Progress -Activity "Pomodoro: $Label" -Completed
        [console]::beep(800, 300)
        [console]::beep(1000, 400)
   }

    for ($cycle = 1; $cycle -le $Loops; $cycle++) {
        Write-Host "--- Cycle $cycle of $Loops ---" -ForegroundColor Magenta
        Write-Host "Starting $WorkMinutes-minute focus session..." -ForegroundColor Green
        Invoke-Timer -Minutes $WorkMinutes -Label "Focus Session ($cycle/$Loops)"

        # Skip the break on the very last cycle
        if ($cycle -lt $Loops) {
            if ($cycle % $CyclesBeforeLongBreak -eq 0) {
                Write-Host "Work session complete! Starting $LongBreakMinutes-minute long break..." -ForegroundColor Blue
                Invoke-Timer -Minutes $LongBreakMinutes -Label "Long Break ($cycle/$Loops)"
            }
            else {
                Write-Host "Work session complete! Starting $BreakMinutes-minute short break..." -ForegroundColor Cyan
                Invoke-Timer -Minutes $BreakMinutes -Label "Short Break ($cycle/$Loops)"
            }
        }
    }
    
    Write-Host "All Pomodoro cycles completed!" -ForegroundColor Yellow
}
