# Parameters are supplied as safely quoted literals by the trusted installed app.
$ErrorActionPreference = 'Stop'
$backup = "$InstallDir.previous"
$log = Join-Path $DataRoot 'update-install.log'
$confirmed = $false
try {
    $expectedInstall = Join-Path $env:LOCALAPPDATA 'Programs\OpenWall'
    if ($InstallDir -ne $expectedInstall -or (Split-Path $Installer) -ne (Join-Path $DataRoot 'Updates')) { throw 'Unexpected update path.' }
    $old = Get-Process -Id $OldPid -ErrorAction SilentlyContinue
    if ($old) { $old | Wait-Process -Timeout 90 -ErrorAction Stop }
    if ((Get-Item -LiteralPath $Installer).Length -ne $ExpectedSize) { throw 'Installer size changed.' }
    if ((Get-FileHash -LiteralPath $Installer -Algorithm SHA256).Hash -ne $ExpectedSha) { throw 'Installer checksum changed.' }
    $setup = Start-Process -FilePath $Installer -ArgumentList '/S', '/KEEPBACKUP=1' -Wait -PassThru
    if ($setup.ExitCode -ne 0) { throw "Installer returned $($setup.ExitCode)." }
    $marker = Get-Content -LiteralPath (Join-Path $InstallDir 'openwall-install.json') -Raw | ConvertFrom-Json
    if ($marker.id -ne 'org.openwall.desktop' -or $marker.version -ne $ExpectedVersion) { throw 'Unexpected installed package identity.' }
    $exe = Join-Path $InstallDir 'OpenWall.exe'
    $info = [Diagnostics.FileVersionInfo]::GetVersionInfo($exe)
    if ($info.ProductVersion.Split('+')[0] -ne $ExpectedVersion) { throw 'Unexpected installed version.' }
    Start-Process -FilePath $exe | Out-Null
    $ack = Join-Path $DataRoot 'launched-version.txt'
    $confirmed = $false
    for ($i = 0; $i -lt 45; $i++) {
        if ((Test-Path -LiteralPath $ack) -and (Get-Content -LiteralPath $ack -Raw) -eq $ExpectedVersion) { $confirmed = $true; break }
        Start-Sleep -Seconds 1
    }
    if (!$confirmed) { throw 'The new app did not confirm a successful launch.' }
    # Only managed application/staging folders are removed. Media and library.json are untouched.
    if (Test-Path -LiteralPath $backup) {
        $oldMarker = Get-Content -LiteralPath (Join-Path $backup 'openwall-install.json') -Raw | ConvertFrom-Json
        if ($oldMarker.id -eq 'org.openwall.desktop') { Remove-Item -LiteralPath $backup -Recurse -Force }
    }
    Remove-Item -LiteralPath (Join-Path $DataRoot 'Updates') -Recurse -Force
    "Installed OpenWall $ExpectedVersion successfully." | Set-Content -LiteralPath $log
} catch {
    $_ | Out-String | Set-Content -LiteralPath $log
    if (!$confirmed -and (Test-Path -LiteralPath $backup)) {
        $failed = "$InstallDir.failed"
        if (!(Test-Path -LiteralPath $failed)) {
            try {
                Rename-Item -LiteralPath $InstallDir -NewName (Split-Path $failed -Leaf)
                Rename-Item -LiteralPath $backup -NewName (Split-Path $InstallDir -Leaf)
                Start-Process -FilePath (Join-Path $InstallDir 'OpenWall.exe') | Out-Null
                Remove-Item -LiteralPath $failed -Recurse -Force
            } catch { $_ | Out-String | Add-Content -LiteralPath $log }
        }
    }
}
