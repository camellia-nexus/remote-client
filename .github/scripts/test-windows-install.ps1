param([string]$Bundle = 'flutter/build/windows/x64/runner/Release')

$ErrorActionPreference = 'Stop'
$client = Join-Path (Resolve-Path $Bundle) 'camellia-remote.exe'
$registration = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Camellia Remote'
if (Test-Path $registration) { throw 'This smoke test requires a clean Windows runner.' }
$principal = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run the installation smoke test in the elevated CI runner.'
}

function Invoke-Client([string]$Executable, [string[]]$ClientArguments) {
    $process = Start-Process -FilePath $Executable -ArgumentList $ClientArguments -PassThru
    if (-not $process.WaitForExit(120000)) { $process.Kill(); throw "Client operation timed out." }
    if ($process.ExitCode -ne 0) { throw "Client operation failed with exit code $($process.ExitCode)." }
}

$installed = $null
try {
    # The second pass exercises replacement of a running installation.
    foreach ($pass in 1..2) {
        Invoke-Client $client @('--silent-install', 'printer=0')
        $directory = (Get-ItemProperty $registration).InstallLocation
        $installed = Join-Path $directory 'Camellia Remote.exe'
        foreach ($name in @('Camellia Remote.exe', 'flutter_windows.dll', 'camellia_remote.dll', 'dartjni.dll', 'data')) {
            if (-not (Test-Path (Join-Path $directory $name))) { throw "Installed package is missing $name." }
        }
        Invoke-Client $installed @('--version')
        if ((Get-Service 'camellia-remote').Status -ne 'Running') { throw 'Installed service is not running.' }
        Write-Output "Installation pass $pass completed."
    }
} finally {
    if ($installed -and (Test-Path $installed)) {
        # Self-removal terminates the executable; verify the resulting state.
        $uninstaller = Start-Process -FilePath $installed -ArgumentList '--uninstall' -PassThru
        if (-not $uninstaller.WaitForExit(60000)) { $uninstaller.Kill(); throw 'Uninstaller timed out.' }
        $deadline = [DateTime]::UtcNow.AddSeconds(45)
        while ((Test-Path $installed) -and [DateTime]::UtcNow -lt $deadline) { Start-Sleep -Milliseconds 200 }
        if (Test-Path $installed) { throw 'Uninstall left the executable in place.' }
        if (Test-Path $registration) { throw 'Uninstall left its registration in place.' }
        if (Get-Service 'camellia-remote' -ErrorAction SilentlyContinue) { throw 'Uninstall left its service in place.' }
    }
}
