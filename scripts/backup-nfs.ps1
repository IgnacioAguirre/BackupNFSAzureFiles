<#
.SYNOPSIS
    Backup NFS File Shares - Runs on Hybrid Runbook Worker (Linux VM)
    Copies data from NFS mount points to local backup directory.

.DESCRIPTION
    This runbook executes on the Hybrid Runbook Worker VM that has
    Azure Files NFS shares mounted at /mnt/nfs/<share-name>.
    It performs a local copy (simulating rsync) to /mnt/backup/<share-name>.

.PARAMETER SourcePath
    Base path where NFS shares are mounted (default: /mnt/nfs)

.PARAMETER DestinationPath
    Base path for local backup destination (default: /mnt/backup)
#>

param(
    [string]$SourcePath = "/mnt/nfs",
    [string]$DestinationPath = "/mnt/backup"
)

$ErrorActionPreference = "Stop"
$timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
$totalErrors = 0
$results = @()

Write-Output "=============================================="
Write-Output "NFS Backup Job Started: $timestamp"
Write-Output "Source:      $SourcePath"
Write-Output "Destination: $DestinationPath"
Write-Output "Hostname:    $(hostname)"
Write-Output "=============================================="

# Discover NFS share directories
$shares = Get-ChildItem -Path $SourcePath -Directory -ErrorAction SilentlyContinue

if (-not $shares -or $shares.Count -eq 0) {
    Write-Error "No NFS shares found at $SourcePath"
    throw "No NFS shares found at $SourcePath"
}

Write-Output "Found $($shares.Count) NFS shares to backup"
Write-Output "----------------------------------------------"

foreach ($share in $shares) {
    $shareName = $share.Name
    $src = Join-Path $SourcePath $shareName
    $dst = Join-Path $DestinationPath $shareName
    $shareStart = Get-Date

    Write-Output ""
    Write-Output "[$shareName] Starting backup..."
    Write-Output "[$shareName] Source:      $src"
    Write-Output "[$shareName] Destination: $dst"

    try {
        # Verify the NFS share is actually mounted (not just an empty local directory)
        $mountCheck = & findmnt -rn -o TARGET "$src" 2>&1
        if (-not $mountCheck) {
            Write-Output "[$shareName] ERROR - Share is NOT mounted at $src (skipping to protect backup)"
            $totalErrors++

            $results += [PSCustomObject]@{
                Share    = $shareName
                Status   = "NOT_MOUNTED"
                Duration = "N/A"
                Files    = 0
            }
            continue
        }
        Write-Output "[$shareName] Mount verified OK"

        # Ensure destination exists
        if (-not (Test-Path $dst)) {
            New-Item -ItemType Directory -Path $dst -Force | Out-Null
            Write-Output "[$shareName] Created destination directory"
        }

        # Use rsync for incremental copy (available on the Linux VM)
        $rsyncOutput = & rsync -avz --delete "$src/" "$dst/" 2>&1
        $rsyncExitCode = $LASTEXITCODE

        if ($rsyncExitCode -eq 0) {
            $duration = (Get-Date) - $shareStart
            Write-Output "[$shareName] SUCCESS - completed in $($duration.TotalSeconds.ToString('F1'))s"

            # Count files for the log
            $fileCount = (Get-ChildItem -Path $dst -Recurse -File -ErrorAction SilentlyContinue).Count
            Write-Output "[$shareName] Files in backup: $fileCount"

            $results += [PSCustomObject]@{
                Share    = $shareName
                Status   = "OK"
                Duration = "$($duration.TotalSeconds.ToString('F1'))s"
                Files    = $fileCount
            }
        }
        else {
            Write-Output "[$shareName] ERROR - rsync exit code: $rsyncExitCode"
            Write-Output "[$shareName] rsync output: $rsyncOutput"
            $totalErrors++

            $results += [PSCustomObject]@{
                Share    = $shareName
                Status   = "FAILED"
                Duration = "N/A"
                Files    = 0
            }
        }
    }
    catch {
        Write-Output "[$shareName] EXCEPTION: $($_.Exception.Message)"
        $totalErrors++

        $results += [PSCustomObject]@{
            Share    = $shareName
            Status   = "EXCEPTION"
            Duration = "N/A"
            Files    = 0
        }
    }
}

# Summary
Write-Output ""
Write-Output "=============================================="
Write-Output "BACKUP SUMMARY - $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
Write-Output "=============================================="
$results | Format-Table -AutoSize | Out-String | Write-Output

$successCount = ($results | Where-Object { $_.Status -eq "OK" }).Count
$failCount = ($results | Where-Object { $_.Status -ne "OK" }).Count

Write-Output "Total shares: $($results.Count)"
Write-Output "Successful:   $successCount"
Write-Output "Failed:       $failCount"

if ($totalErrors -gt 0) {
    Write-Output ""
    Write-Output "RESULT: FAILED ($totalErrors errors)"
    throw "Backup completed with $totalErrors errors - check logs above"
}
else {
    Write-Output ""
    Write-Output "RESULT: SUCCESS - All shares backed up"
}
