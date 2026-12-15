# Postulant Updates

Aplica el parche de `Testing.Postulant.WPF` a la instalación ClickOnce de la cuenta de Windows que ejecuta el script. Verifica el EXE y `Testing.Postulant.WPF.Support.dll` con SHA-256 y respalda los archivos existentes antes de escribir.

Si hay varias versiones instaladas, abre la aplicación que quieres actualizar para que el script pueda encontrar su carpeta. Si la aplicación solicita cerrar, confirma el cierre. Cuando termine, vuelve a abrir Postulant desde su acceso directo habitual.

Desde una copia del repositorio, ejecuta en PowerShell:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\update.ps1
```

Puedes usar `-WhatIf` para comprobar qué carpeta detecta o `-InstallPath` para indicar una carpeta concreta de la instalación ClickOnce.

Para descargar y aplicar el parche desde el repositorio público, ejecuta este bloque completo en PowerShell:

```powershell
& {
    $base = 'https://raw.githubusercontent.com/JMS23w/postulant-updates/main'
    $dir = Join-Path $env:TEMP ('postulant-updates-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $dir -ErrorAction Stop | Out-Null
    foreach ($file in 'update.ps1', 'Testing.Postulant.WPF.exe', 'Testing.Postulant.WPF.Support.dll') {
        Invoke-WebRequest -Uri "$base/$file" -OutFile (Join-Path $dir $file) -UseBasicParsing -ErrorAction Stop
    }
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $dir 'update.ps1')
}
```

Los tres archivos deben viajar juntos. Cuando prepares otra versión, reemplaza los binarios en el repositorio y actualiza sus SHA-256 en `update.ps1` en el mismo commit.
