# Installs dotyard on Windows.
#
# Run it in Windows PowerShell 5.1 or PowerShell 7:
#   irm https://github.com/PaleBluDot/dotyard/releases/latest/download/bootstrap.ps1 | iex
#
# dotyard is a Bash program, so it needs the Bash that comes with Git for
# Windows. This script installs Git when that Bash is missing, downloads
# dotyard from the latest release, checks the download, and starts dotyard's
# own installer with it. It doesn't need admin rights, but Git's installer asks
# for them when the account has them.
#
# With -DryRun it only says what it would do. The README has that command.
#
# Through "iex" this runs inside the user's own PowerShell window. So it never
# uses "exit", which would close that window, and it changes settings such as
# $ErrorActionPreference only inside a function.
# Keep this file plain ASCII: PowerShell 5.1 misreads other characters.

param(
    # Only say what would happen. Downloads, installs and changes nothing.
    [switch]$DryRun
)

# Prints one line, marked as coming from this script.
# Arguments: Message, the text to print.
function Write-BootstrapMessage {
    # Write-Host is right here: the text is for the user, and must not end up
    # in the output of the function that prints it.
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingWriteHost', '')]
    param([string]$Message)

    Write-Host "dotyard: $Message"
}

# Finds the bash.exe of Git for Windows.
# It looks only inside Git's own folder. Searching PATH for bash could find
# C:\Windows\System32\bash.exe, which starts WSL, and dotyard doesn't use WSL.
# Returns the full path, or nothing when it isn't there.
function Find-GitBash {
    $gitFolders = @()

    # The Git on PATH, wherever it is installed. It answers with a folder like
    # C:/Program Files/Git/mingw64/libexec/git-core, three levels too deep.
    if (Get-Command git -ErrorAction SilentlyContinue) {
        $gitProgramsFolder = git --exec-path
        if ($gitProgramsFolder) {
            $gitFolders += Join-Path $gitProgramsFolder '../../..'
        }
    }

    # The default folders, for all users and for one user. A Git that was
    # installed a moment ago isn't on this window's PATH yet.
    $gitFolders += Join-Path $env:ProgramFiles 'Git'
    $gitFolders += Join-Path $env:LOCALAPPDATA 'Programs/Git'

    foreach ($gitFolder in $gitFolders) {
        $bashPath = Join-Path $gitFolder 'bin/bash.exe'
        if (Test-Path -LiteralPath $bashPath) {
            return (Resolve-Path -LiteralPath $bashPath).ProviderPath
        }
    }
}

# Installs Git for Windows with winget. Without admin rights, Git's installer
# puts it in the user's own folder. Stops with an error when it fails.
function Install-GitForWindows {
    $manualInstallHint = 'Install Git from https://git-scm.com/download/win, then run this again.'

    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        throw "Git for Windows is needed, and winget isn't here to install it. $manualInstallHint"
    }

    Write-BootstrapMessage 'installing Git for Windows with winget'
    # Out-Host shows winget's output instead of returning it.
    winget install --exact --id Git.Git --source winget --accept-package-agreements --accept-source-agreements | Out-Host
    if ($LASTEXITCODE -ne 0) {
        throw "winget couldn't install Git (exit code $LASTEXITCODE). $manualInstallHint"
    }
}

# Tells whether Developer Mode is on, from the setting Windows keeps in the
# registry. Returns true or false. The setting is missing when it was never on.
function Test-DeveloperMode {
    $settingsKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock'
    $settings = Get-ItemProperty -Path $settingsKey -ErrorAction SilentlyContinue
    return ($null -ne $settings -and $settings.AllowDevelopmentWithoutDevLicense -eq 1)
}

# Downloads one file of the latest release.
# Arguments: FileName, its name in the release. DestinationFolder, where to
# save it, under the same name. Stops with an error when the download fails.
function Save-ReleaseFile {
    param([string]$FileName, [string]$DestinationFolder)

    $fileUrl = "https://github.com/PaleBluDot/dotyard/releases/latest/download/$FileName"
    # PowerShell 5.1 downloads very slowly while it draws a progress bar.
    $ProgressPreference = 'SilentlyContinue'
    try {
        # -UseBasicParsing: without it, 5.1 depends on Internet Explorer.
        Invoke-WebRequest -Uri $fileUrl -OutFile (Join-Path $DestinationFolder $FileName) -UseBasicParsing
    } catch {
        # There is no response at all when the network is down.
        $response = $_.Exception.Response
        if ($response -and [int]$response.StatusCode -eq 404) {
            throw "$fileUrl wasn't found (404). Either dotyard has no release with this file yet, or its GitHub repo is private: then GitHub gives a 404 to everyone who isn't logged in, and this script can't log in."
        }
        throw "downloading $fileUrl failed: $($_.Exception.Message)"
    }
}

# Checks the downloaded dotyard file against the release's SHA256SUMS, which
# has lines like "<checksum>  <file name>".
# Arguments: DownloadFolder, the folder with both files.
# Stops with an error when the checksum is missing or different.
function Assert-DotyardChecksum {
    param([string]$DownloadFolder)

    $expectedChecksum = ''
    foreach ($line in Get-Content -LiteralPath (Join-Path $DownloadFolder 'SHA256SUMS')) {
        $checksum, $fileName = $line -split '\s+', 2
        if ($fileName -eq 'dotyard') {
            $expectedChecksum = $checksum
        }
    }
    if (-not $expectedChecksum) {
        throw 'SHA256SUMS has no checksum for dotyard, so the download was not used.'
    }

    $actualChecksum = (Get-FileHash -LiteralPath (Join-Path $DownloadFolder 'dotyard') -Algorithm SHA256).Hash
    # -ne ignores upper and lower case, which differ between the two.
    if ($actualChecksum -ne $expectedChecksum) {
        throw "the checksum of the downloaded dotyard is wrong, so it was not used. Expected $expectedChecksum, got $actualChecksum."
    }
}

# Starts dotyard's own installer with Git Bash.
# Arguments: BashPath, Git's bash.exe. DownloadFolder, the folder with dotyard.
# Stops with an error when the installer fails.
function Invoke-DotyardInstaller {
    param([string]$BashPath, [string]$DownloadFolder)

    # dotyard installs itself only when Bash reads it from standard input, as
    # in "curl ... | bash". Started as a file, it opens the interactive setup.
    # Bash does the "<", because a PowerShell pipe can change the file's bytes.
    # Going to the folder first keeps its path, which can have spaces, out of
    # the command. /usr/bin/bash is Git's own Bash, never WSL's.
    Push-Location -LiteralPath $DownloadFolder
    try {
        & $BashPath -c '/usr/bin/bash < dotyard'
        if ($LASTEXITCODE -ne 0) {
            throw "dotyard's installer failed (exit code $LASTEXITCODE). Its messages are above."
        }
    } finally {
        Pop-Location
    }
}

# Does the whole installation, in order.
# Arguments: DryRun, to only say what would happen.
function Install-Dotyard {
    param([switch]$DryRun)

    # Stop at the first error. Set in here, it ends with this function.
    $ErrorActionPreference = 'Stop'

    if (-not (Test-DeveloperMode)) {
        Write-Warning "Developer Mode is off. dotyard makes symlinks, and Windows allows those only with Developer Mode on or as admin. Turn it on in Windows Settings (search for 'developer settings'). This script doesn't change it."
    }

    $bashPath = Find-GitBash
    if ($DryRun) {
        if ($bashPath) {
            Write-BootstrapMessage "would use $bashPath"
        } else {
            Write-BootstrapMessage 'would install Git for Windows with winget'
        }
        Write-BootstrapMessage 'would download dotyard from its latest release, check it, and start its installer'
        Write-BootstrapMessage 'dry run: nothing was changed'
        return
    }

    if (-not $bashPath) {
        Install-GitForWindows
        $bashPath = Find-GitBash
        if (-not $bashPath) {
            throw "Git was installed, but its bash.exe wasn't found. Open a new PowerShell window and run this again."
        }
    }
    Write-BootstrapMessage "using $bashPath"

    # A new folder with a random name, removed at the end, also after an error.
    $downloadFolder = Join-Path ([IO.Path]::GetTempPath()) "dotyard-$([Guid]::NewGuid())"
    New-Item -ItemType Directory -Path $downloadFolder | Out-Null
    try {
        Write-BootstrapMessage 'downloading the latest release'
        Save-ReleaseFile -FileName 'dotyard' -DestinationFolder $downloadFolder
        Save-ReleaseFile -FileName 'SHA256SUMS' -DestinationFolder $downloadFolder
        Assert-DotyardChecksum -DownloadFolder $downloadFolder

        Write-BootstrapMessage "starting dotyard's installer"
        Invoke-DotyardInstaller -BashPath $bashPath -DownloadFolder $downloadFolder
    } finally {
        Remove-Item -LiteralPath $downloadFolder -Recurse -Force
    }

    Write-BootstrapMessage 'done. Open Git Bash to use the dotyard command.'
}

# On the last line, so a download that was cut off runs nothing.
Install-Dotyard -DryRun:$DryRun
