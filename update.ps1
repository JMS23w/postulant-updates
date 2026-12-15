[CmdletBinding(SupportsShouldProcess)]
param([string]$InstallPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$baseUrl = 'https://raw.githubusercontent.com/JMS23w/postulant-updates/main'
$exeName = 'Testing.Postulant.WPF.exe'
$files = @(
    @{ Name = $exeName }
    @{ Name = 'Testing.Postulant.WPF.Support.dll' }
)

function Test-FileContentEqual($firstPath, $secondPath) {
    $first = [IO.File]::ReadAllBytes($firstPath)
    $second = [IO.File]::ReadAllBytes($secondPath)
    return [System.Collections.StructuralComparisons]::StructuralEqualityComparer.Equals($first, $second)
}

$cache = Join-Path $env:LOCALAPPDATA 'Apps\2.0'
if (-not (Test-Path -LiteralPath $cache -PathType Container)) {
    throw 'No se encontro la carpeta ClickOnce del usuario. Instala Postulant con setup.exe e inicia la aplicacion una vez con esta cuenta de Windows.'
}
$cache = (Get-Item -LiteralPath $cache).FullName
if ($InstallPath) {
    $target = Get-Item -LiteralPath $InstallPath
    if (-not $target.PSIsContainer -or -not $target.FullName.StartsWith("$cache\", [StringComparison]::OrdinalIgnoreCase)) {
        throw "Selecciona una carpeta de instalacion dentro de $cache."
    }
    $target = $target.FullName
} else {
    $candidates = @(Get-ChildItem -LiteralPath $cache -Filter $exeName -File -Recurse)
    if ($candidates.Count -eq 0) {
        throw "No se encontro $exeName en $cache. Inicia la aplicacion una vez con esta cuenta de Windows."
    }
    if ($candidates.Count -gt 1) {
        $runningPaths = @(Get-Process -Name 'Testing.Postulant.WPF' -ErrorAction SilentlyContinue | ForEach-Object Path)
        $active = @($candidates | Where-Object { $_.FullName -in $runningPaths })
        if ($active.Count -ne 1) {
            $paths = $candidates.DirectoryName -join "`n"
            throw "Hay varias instalaciones. Abre la que quieres actualizar y vuelve a ejecutar el parche, o indica la carpeta con -InstallPath.`n$paths"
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
$lockPath = Join-Path $backupRoot 'update.lock'
try {
    $lock = [IO.File]::Open($lockPath, 'OpenOrCreate', 'ReadWrite', 'None')
} catch [IO.IOException] {
    throw "No se pudo obtener acceso exclusivo a $lockPath. Si ya se esta ejecutando el parche, espera a que termine."
}

try {
    foreach ($file in $files) {
        $file.Source = [IO.Path]::GetTempFileName()
        Invoke-WebRequest -Uri "$baseUrl/$($file.Name)" -OutFile $file.Source -UseBasicParsing
    }

    $changes = @(foreach ($file in $files) {
        $file.Destination = Join-Path $target $file.Name
        if (Test-Path -LiteralPath $file.Destination -PathType Container) {
            throw "Existe una carpeta con el nombre del archivo de destino: $($file.Destination)"
        }
        $file.Existed = Test-Path -LiteralPath $file.Destination -PathType Leaf
        if (-not $file.Existed -or -not (Test-FileContentEqual $file.Destination $file.Source)) {
            $file
        }
    })
    if ($changes.Count -eq 0) {
        Write-Host "Parche ya instalado. EXE y DLL verificados en $target"
        return
    }

    foreach ($process in (Get-Process -Name 'Testing.Postulant.WPF' -ErrorAction SilentlyContinue)) {
        if ($process.Path -eq $targetExe -and -not $process.HasExited) {
            if (-not $process.CloseMainWindow() -or -not $process.WaitForExit(10000)) {
                throw 'Cierra Postulant y ejecuta el parche otra vez.'
            }
        }
    }

    $backup = Join-Path $backupRoot ((Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N'))
    New-Item -Path $backup -ItemType Directory | Out-Null
    foreach ($file in $files) {
        if ($file.Existed) {
            Copy-Item -LiteralPath $file.Destination -Destination (Join-Path $backup $file.Name)
        }
    }

    $written = [System.Collections.Generic.List[hashtable]]::new()
    try {
        foreach ($file in $changes) {
            $written.Add($file)
            Copy-Item -LiteralPath $file.Source -Destination $file.Destination -Force
        }
        foreach ($file in $files) {
            if (-not (Test-FileContentEqual $file.Destination $file.Source)) {
                throw "Fallo la verificacion de $($file.Name) despues de copiar."
            }
        }
    } catch {
        $patchError = $_
        $restoreErrors = @(foreach ($file in $written) {
            try {
                if ($file.Existed) {
                    $original = Join-Path $backup $file.Name
                    if (-not (Test-Path -LiteralPath $file.Destination -PathType Leaf) -or
                        -not (Test-FileContentEqual $file.Destination $original)) {
                        Copy-Item -LiteralPath $original -Destination $file.Destination -Force
                    }
                } elseif (Test-Path -LiteralPath $file.Destination -PathType Leaf) {
                    Remove-Item -LiteralPath $file.Destination -Force
                }
            } catch {
                "$($file.Name): $($_.Exception.Message)"
            }
        })
        if ($restoreErrors.Count -gt 0) {
            throw "Fallo el parche y quedo pendiente parte de la restauracion. Respaldo: $backup. Error de copia: $($patchError.Exception.Message). Error de restauracion: $($restoreErrors -join '; ')"
        }
        throw "Fallo el parche y se restauraron los archivos anteriores. Respaldo: $backup. Error: $($patchError.Exception.Message)"
    }

    Write-Host "Parche instalado. EXE y DLL verificados en $target"
    Write-Host "Respaldo: $backup"
    try {
        Start-Process -FilePath $targetExe -WorkingDirectory $target
    } catch {
        throw "El parche quedo instalado y verificado. No se pudo abrir Postulant automaticamente: $($_.Exception.Message). Puedes abrirlo desde su acceso directo."
    }
} finally {
    $lock.Dispose()
    foreach ($file in $files) {
        if ($file.ContainsKey('Source')) {
            Remove-Item -LiteralPath $file.Source -Force -ErrorAction SilentlyContinue
        }
    }
}
