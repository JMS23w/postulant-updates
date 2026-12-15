$ErrorActionPreference = 'Stop'
if ($args.Count -gt 0) {
    throw 'Ejecuta update.ps1 sin argumentos.'
}

$baseUrl = 'https://raw.githubusercontent.com/JMS23w/postulant-updates/main'
$processName = 'Testing.Postulant.WPF'
$exeName = "$processName.exe"
$fileNames = @($exeName, "$processName.Support.dll")

# Buscar la instalacion ClickOnce mas reciente.
$root = Join-Path $env:LOCALAPPDATA 'Apps\2.0'
$installed = Get-ChildItem -LiteralPath $root -File -Recurse -Filter $exeName -ErrorAction SilentlyContinue |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $installed) {
    throw "No se encontro $exeName. Abre Postulant una vez y vuelve a ejecutar el actualizador."
}
$target = $installed.DirectoryName

$backupRoot = Join-Path $env:LOCALAPPDATA 'PostulantUpdates\Backups'
New-Item -Path $backupRoot -ItemType Directory -Force | Out-Null
$lock = [IO.File]::Open((Join-Path $backupRoot 'update.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
$downloads = @{}
try {
    # Descargar los dos archivos de Postulant.
    foreach ($name in $fileNames) {
        $downloads[$name] = [IO.Path]::GetTempFileName()
        Invoke-WebRequest -Uri "$baseUrl/$name" -OutFile $downloads[$name] -UseBasicParsing
    }

    # Cerrar Postulant si esta abierto.
    Get-Process -Name $processName -ErrorAction SilentlyContinue |
        Stop-Process -Force -PassThru | Wait-Process -Timeout 10

    # Respaldar y reemplazar el EXE y la DLL.
    $backup = Join-Path $backupRoot ([guid]::NewGuid().ToString())
    New-Item -Path $backup -ItemType Directory | Out-Null
    foreach ($name in $fileNames) {
        $destination = Join-Path $target $name
        if (Test-Path -LiteralPath $destination -PathType Container) {
            throw "Existe una carpeta en el destino del archivo: $destination"
        }
        if (Test-Path -LiteralPath $destination -PathType Leaf) {
            Copy-Item -LiteralPath $destination -Destination $backup
        }
    }
    Write-Host "Respaldo: $backup"

    try {
        foreach ($name in $fileNames) {
            Copy-Item -LiteralPath $downloads[$name] -Destination (Join-Path $target $name) -Force
        }
    } catch {
        foreach ($name in $fileNames) {
            $original = Join-Path $backup $name
            $destination = Join-Path $target $name
            if (Test-Path -LiteralPath $original -PathType Leaf) {
                Copy-Item -LiteralPath $original -Destination $destination -Force -ErrorAction Continue
            } elseif (Test-Path -LiteralPath $destination -PathType Leaf) {
                Remove-Item -LiteralPath $destination -Force -ErrorAction Continue
            }
        }
        throw
    }

    try {
        Add-Type -AssemblyName System.Windows.Forms
        [System.Windows.Forms.Clipboard]::Clear()
    } catch {
        Write-Warning 'No se pudo limpiar el portapapeles.'
    }
    Write-Host 'Postulant actualizado.'
} finally {
    $lock.Dispose()
    foreach ($path in $downloads.Values) {
        Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
    }
}
