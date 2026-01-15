# Define parameters and help
param (
    [switch]$All,
    [switch]$StandardPython,
    [switch]$Anaconda,
    [switch]$Mambaforge,
    [switch]$Help
)

# Function to display help
function Show-Help {
    Write-Host "Usage: .\cleanup_script.ps1 [-All] [-StandardPython] [-Anaconda] [-Mambaforge] [-Help]"
    Write-Host "  -All: Remove all Python distributions."
    Write-Host "  -StandardPython: Remove standard Python distribution."
    Write-Host "  -Anaconda: Remove Anaconda distribution."
    Write-Host "  -Mambaforge: Remove Mambaforge distribution."
    Write-Host "  -Help: Show this help message."
    exit
}

# Display help if requested
if ($Help) {
    Show-Help
}

# Check if no switches are provided and prompt for confirmation
if (-not ($All -or $StandardPython -or $Anaconda -or $Mambaforge -or $Help)) {
    $response = Read-Host "No switches provided. Do you want to perform a full cleanup? (Y/N)"
    if ($response -ne 'Y') {
        Write-Host "Operation cancelled. Use -Help switch for usage information."
        exit
    }
    $All = $true
}

# Function to check if the script is running as an administrator
function Test-Administrator {
    $currentUser = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($currentUser)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Function to build argument list from the script's parameters
function Build-ArgumentList {
    $argList = ""
    if ($All) { $argList += "-All " }
    if ($StandardPython) { $argList += "-StandardPython " }
    if ($Anaconda) { $argList += "-Anaconda " }
    if ($Mambaforge) { $argList += "-Mambaforge " }
    return $argList.TrimEnd()
}

# Request elevation if required
if (-not (Test-Administrator)) {
    $arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$($MyInvocation.MyCommand.Definition)`" $(Build-ArgumentList)"
    Start-Process powershell -Verb RunAs -ArgumentList $arguments
    exit
}

Write-Host "=== Python Environment Cleanup Script ===" -ForegroundColor Cyan
Write-Host "Running with Administrator privileges..." -ForegroundColor Green
Write-Host ""

# Create backup directory
$timestamp = Get-Date -Format "yyyyMMddHHmmss"
$backupDirectory = "$env:USERPROFILE\Desktop\PythonCleanupBackup_$timestamp"
if (-not (Test-Path $backupDirectory)) {
    New-Item -ItemType Directory -Path $backupDirectory | Out-Null
    Write-Host "Created backup directory: $backupDirectory" -ForegroundColor Green
}

# Backup current PATH variables before any modifications
Write-Host "`nBacking up PATH environment variables..." -ForegroundColor Yellow
$userPath = [System.Environment]::GetEnvironmentVariable('PATH', 'User')
$machinePath = [System.Environment]::GetEnvironmentVariable('PATH', 'Machine')

$userPath | Out-File "$backupDirectory\PATH_User_Backup.txt"
$machinePath | Out-File "$backupDirectory\PATH_Machine_Backup.txt"
Write-Host "PATH backups saved to backup directory" -ForegroundColor Green

# Backup other environment variables
Write-Host "`nBacking up Python-related environment variables..." -ForegroundColor Yellow
$envVarsToBackup = @('PYTHONPATH', 'CONDA_PREFIX', 'MAMBA_ROOT_PREFIX', 'MAMBA_EXE', 'PYTHONHOME')
$envBackup = @{}
foreach ($var in $envVarsToBackup) {
    $userVal = [System.Environment]::GetEnvironmentVariable($var, 'User')
    $machineVal = [System.Environment]::GetEnvironmentVariable($var, 'Machine')
    if ($userVal -or $machineVal) {
        $envBackup[$var] = @{User = $userVal; Machine = $machineVal}
    }
}
$envBackup | ConvertTo-Json | Out-File "$backupDirectory\EnvironmentVariables_Backup.json"

# Function to check if Chocolatey is installed
function Test-ChocolateyInstalled {
    $chocoPath = Get-Command "choco" -ErrorAction SilentlyContinue
    return $null -ne $chocoPath
}

# Uninstall via Chocolatey if installed
if (Test-ChocolateyInstalled) {
    Write-Host "`nAttempting uninstall via Chocolatey..." -ForegroundColor Yellow
    
    if ($All -or $StandardPython) {
        Write-Host "  Uninstalling Python via Chocolatey..."
        choco uninstall python python3 python2 -y --all-versions 2>&1 | Out-Null
        Write-Host "  Python uninstall via Chocolatey completed" -ForegroundColor Green
    }
    if ($All -or $Mambaforge) {
        Write-Host "  Uninstalling Mambaforge via Chocolatey..."
        choco uninstall mambaforge -y 2>&1 | Out-Null
        Write-Host "  Mambaforge uninstall via Chocolatey completed" -ForegroundColor Green
    }
    if ($All -or $Anaconda) {
        Write-Host "  Uninstalling Anaconda via Chocolatey..."
        choco uninstall anaconda3 anaconda2 miniconda miniconda3 -y 2>&1 | Out-Null
        Write-Host "  Anaconda uninstall via Chocolatey completed" -ForegroundColor Green
    }
} else {
    Write-Host "`nChocolatey not detected, skipping Chocolatey uninstall" -ForegroundColor Gray
}

# Function to uninstall via registry (faster than Win32_Product)
function Uninstall-ViaRegistry {
    param([string]$DisplayNamePattern)
    
    $uninstallKeys = @(
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\Software\Wow6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    
    foreach ($key in $uninstallKeys) {
        Get-ItemProperty $key -ErrorAction SilentlyContinue | 
            Where-Object { $_.DisplayName -match $DisplayNamePattern } |
            ForEach-Object {
                if ($_.UninstallString) {
                    Write-Host "  Found: $($_.DisplayName)"
                    try {
                        $uninstallString = $_.UninstallString
                        if ($uninstallString -match 'MsiExec\.exe') {
                            $productCode = $_.PSChildName
                            Start-Process "msiexec.exe" -ArgumentList "/x $productCode /qn /norestart" -Wait -NoNewWindow
                        } elseif ($uninstallString -match '\.exe') {
                            $exePath = ($uninstallString -replace '"', '').Trim()
                            if (Test-Path $exePath) {
                                Start-Process $exePath -ArgumentList "/S", "/uninstall" -Wait -NoNewWindow -ErrorAction SilentlyContinue
                            }
                        }
                        Write-Host "    Uninstalled: $($_.DisplayName)" -ForegroundColor Green
                    } catch {
                        Write-Host "    Failed to uninstall: $($_.DisplayName)" -ForegroundColor Red
                    }
                }
            }
    }
}

# Uninstall applications
Write-Host "`nUninstalling Python distributions via Windows Installer..." -ForegroundColor Yellow

if ($All -or $StandardPython) {
    Write-Host "  Searching for Python installations..."
    Uninstall-ViaRegistry -DisplayNamePattern "Python [0-9]"
}
if ($All -or $Anaconda) {
    Write-Host "  Searching for Anaconda installations..."
    Uninstall-ViaRegistry -DisplayNamePattern "(Anaconda|Miniconda)"
}
if ($All -or $Mambaforge) {
    Write-Host "  Searching for Mambaforge installations..."
    Uninstall-ViaRegistry -DisplayNamePattern "Mambaforge"
}

# Remove directories
Write-Host "`nRemoving Python-related directories..." -ForegroundColor Yellow
$pathsToRemove = @(
    "$env:LOCALAPPDATA\Programs\Python",
    "$env:USERPROFILE\Anaconda3",
    "$env:USERPROFILE\anaconda3",
    "$env:USERPROFILE\Miniconda3",
    "$env:USERPROFILE\miniconda3",
    "$env:ProgramFiles\Python",
    "$env:ProgramFiles\Anaconda3",
    "$env:ProgramFiles(x86)\Python",
    "$env:ProgramFiles(x86)\Anaconda3",
    "$env:USERPROFILE\Mambaforge",
    "$env:ProgramFiles\Mambaforge",
    "$env:USERPROFILE\.conda",
    "$env:USERPROFILE\.condarc"
)

foreach ($path in $pathsToRemove) {
    if (Test-Path $path) {
        try {
            Remove-Item -Recurse -Force $path -ErrorAction Stop
            Write-Host "  Removed: $path" -ForegroundColor Green
        } catch {
            Write-Host "  Failed to remove: $path (may be in use)" -ForegroundColor Red
        }
    }
}

# Clean PATH environment variable (CRITICAL FIX)
Write-Host "`nCleaning PATH environment variable..." -ForegroundColor Yellow
$pathPatternsToRemove = @('Python', 'Anaconda', 'Mambaforge', 'conda', 'mamba', 'Miniconda')

foreach ($scope in @('User', 'Machine')) {
    $currentPath = [System.Environment]::GetEnvironmentVariable('PATH', $scope)
    if ($currentPath) {
        $pathEntries = $currentPath -split ';' | Where-Object { $_ -ne '' }
        $originalCount = $pathEntries.Count
        
        $cleanedEntries = $pathEntries | Where-Object {
            $entry = $_
            $shouldKeep = $true
            foreach ($pattern in $pathPatternsToRemove) {
                if ($entry -match [regex]::Escape($pattern)) {
                    $shouldKeep = $false
                    Write-Host "  Removing from $scope PATH: $entry" -ForegroundColor Gray
                    break
                }
            }
            $shouldKeep
        }
        
        $removedCount = $originalCount - $cleanedEntries.Count
        if ($removedCount -gt 0) {
            $newPath = $cleanedEntries -join ';'
            [System.Environment]::SetEnvironmentVariable('PATH', $newPath, $scope)
            Write-Host "  Cleaned $removedCount entries from $scope PATH" -ForegroundColor Green
        } else {
            Write-Host "  No Python-related entries found in $scope PATH" -ForegroundColor Gray
        }
    }
}

# Remove other Python-specific environment variables
Write-Host "`nRemoving Python-specific environment variables..." -ForegroundColor Yellow
$envVarsToRemove = @('PYTHONPATH', 'CONDA_PREFIX', 'MAMBA_ROOT_PREFIX', 'MAMBA_EXE', 'PYTHONHOME')

foreach ($var in $envVarsToRemove) {
    $userVal = [System.Environment]::GetEnvironmentVariable($var, 'User')
    $machineVal = [System.Environment]::GetEnvironmentVariable($var, 'Machine')
    
    if ($userVal) {
        [System.Environment]::SetEnvironmentVariable($var, $null, 'User')
        Write-Host "  Removed $var from User scope" -ForegroundColor Green
    }
    if ($machineVal) {
        [System.Environment]::SetEnvironmentVariable($var, $null, 'Machine')
        Write-Host "  Removed $var from Machine scope" -ForegroundColor Green
    }
}

# Function to backup and remove registry key
function Backup-AndRemoveRegistryKey {
    param (
        [string]$KeyPath,
        [string]$BackupDirectory
    )

    if (Test-Path $KeyPath) {
        $keyName = ($KeyPath -replace ':', '' -replace '\\', '_')
        $backupFile = "$BackupDirectory\Registry_$keyName.reg"
        
        try {
            $regPath = $KeyPath -replace 'HKCU:', 'HKEY_CURRENT_USER' -replace 'HKLM:', 'HKEY_LOCAL_MACHINE'
            reg export $regPath $backupFile /y 2>&1 | Out-Null
            Write-Host "  Backed up: $KeyPath" -ForegroundColor Gray
            
            Remove-Item $KeyPath -Recurse -Force -ErrorAction Stop
            Write-Host "  Removed: $KeyPath" -ForegroundColor Green
        } catch {
            Write-Host "  Failed to process: $KeyPath" -ForegroundColor Red
        }
    }
}

# Backup and remove registry keys
Write-Host "`nBacking up and removing registry keys..." -ForegroundColor Yellow
$registryKeysToRemove = @(
    'HKCU:\Software\Python',
    'HKLM:\Software\Python',
    'HKCU:\Software\Anaconda',
    'HKLM:\Software\Anaconda',
    'HKCU:\Software\Continuum',
    'HKLM:\Software\Continuum',
    'HKCU:\Software\Mambaforge',
    'HKLM:\Software\Mambaforge'
)

foreach ($key in $registryKeysToRemove) {
    Backup-AndRemoveRegistryKey -KeyPath $key -BackupDirectory $backupDirectory
}

# Summary
Write-Host "`n=== Cleanup Complete ===" -ForegroundColor Cyan
Write-Host "All backups have been saved to:" -ForegroundColor Green
Write-Host "  $backupDirectory" -ForegroundColor White
Write-Host "`nTo restore your original PATH if needed, see:" -ForegroundColor Yellow
Write-Host "  PATH_User_Backup.txt" -ForegroundColor White
Write-Host "  PATH_Machine_Backup.txt" -ForegroundColor White
Write-Host "`nPlease restart your system for all changes to take effect." -ForegroundColor Cyan
Write-Host ""
