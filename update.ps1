[CmdletBinding(SupportsShouldProcess)]
param([string]$InstallPath)

$ErrorActionPreference = 'Stop'

$baseUrl = 'https://raw.githubusercontent.com/JMS23w/postulant-updates/main'
$exeName = 'Testing.Postulant.WPF.exe'
$fileNames = @($exeName, 'Testing.Postulant.WPF.Support.dll')
$cache = Join-Path $env:LOCALAPPDATA 'Apps\2.0'

if ($InstallPath) {
    $target = (Get-Item -LiteralPath $InstallPath).FullName
    if (-not $target.StartsWith("$cache\", [StringComparison]::OrdinalIgnoreCase)) {
        throw "Selecciona una carpeta de instalacion dentro de $cache."
    }
} else {
    $candidates = @(Get-ChildItem -LiteralPath $cache -Filter $exeName -File -Recurse -ErrorAction SilentlyContinue)
    if ($candidates.Count -eq 0) {
        throw "No se encontro $exeName en $cache. Inicia la aplicacion una vez con esta cuenta de Windows."
    }
    if ($candidates.Count -gt 1) {
        $runningPaths = @(Get-Process -Name 'Testing.Postulant.WPF' -ErrorAction SilentlyContinue | ForEach-Object Path)
        $active = @($candidates | Where-Object { $_.FullName -in $runningPaths })
        if ($active.Count -ne 1) {
            throw 'Hay varias instalaciones. Abre la que quieres actualizar o usa -InstallPath.'
        }
        $candidates = $active
    }
    $target = $candidates[0].DirectoryName
}

$targetExe = Join-Path $target $exeName
if (-not (Test-Path -LiteralPath $targetExe -PathType Leaf)) {
    throw "No se encontro el ejecutable instalado en $target."
}
if (-not $PSCmdlet.ShouldProcess($target, 'Aplicar el parche de Postulant (EXE y DLL)')) {
    return
}

$backupRoot = Join-Path $env:LOCALAPPDATA 'PostulantUpdates\Backups'
New-Item -Path $backupRoot -ItemType Directory -Force | Out-Null
$lock = [IO.File]::Open((Join-Path $backupRoot 'update.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
$downloads = @{}
try {
    foreach ($name in $fileNames) {
        $downloads[$name] = [IO.Path]::GetTempFileName()
        Invoke-WebRequest -Uri "$baseUrl/$name" -OutFile $downloads[$name] -UseBasicParsing
    }

    foreach ($process in (Get-Process -Name 'Testing.Postulant.WPF' -ErrorAction SilentlyContinue)) {
        if ($process.Path -eq $targetExe -and -not $process.HasExited -and
            (-not $process.CloseMainWindow() -or -not $process.WaitForExit(10000))) {
            throw 'Cierra Postulant y ejecuta el parche otra vez.'
        }
    }

    $backup = Join-Path $backupRoot ([guid]::NewGuid().ToString())
    New-Item -Path $backup -ItemType Directory | Out-Null
    foreach ($name in $fileNames) {
        $destination = Join-Path $target $name
        if (Test-Path -LiteralPath $destination -PathType Container) {
            throw "Existe una carpeta con el nombre del archivo de destino: $destination"
        }
        if (Test-Path -LiteralPath $destination -PathType Leaf) {
            Copy-Item -LiteralPath $destination -Destination $backup
        }
    }

    $attempted = @()
    try {
        foreach ($name in $fileNames) {
            $attempted += $name
            Copy-Item -LiteralPath $downloads[$name] -Destination (Join-Path $target $name) -Force
        }
    } catch {
        foreach ($name in $attempted) {
            $original = Join-Path $backup $name
            $destination = Join-Path $target $name
            if (Test-Path -LiteralPath $original -PathType Leaf) {
                Copy-Item -LiteralPath $original -Destination $destination -Force -ErrorAction Continue
            } elseif (Test-Path -LiteralPath $destination -PathType Leaf) {
                Remove-Item -LiteralPath $destination -Force -ErrorAction Continue
            }
        }
        throw "Fallo la copia. Respaldo: $backup. Error: $($_.Exception.Message)"
    }

    Write-Host "Parche instalado en $target"
    Write-Host "Respaldo: $backup"
    Start-Process -FilePath $targetExe -WorkingDirectory $target
} finally {
    $lock.Dispose()
    foreach ($path in $downloads.Values) {
        Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
    }
}
