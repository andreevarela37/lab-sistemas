# Abre la ventana. Lo llama instalar-lab.ps1 con permisos de administrador.
Add-Type -AssemblyName PresentationFramework
try {
    Import-Module "$PSScriptRoot\BasesDatos.psm1" -DisableNameChecking
    Import-Module "$PSScriptRoot\Catalogo.psm1" -DisableNameChecking
    Import-Module "$PSScriptRoot\Ventana.psm1" -DisableNameChecking
    $catalogo = Get-Catalogo "$PSScriptRoot\..\config\programas.json"
    $errores = @(Test-Catalogo $catalogo)
    if ($errores) { throw "programas.json tiene errores:`n" + ($errores -join "`n") }
    $ajustes = Get-Content "$PSScriptRoot\..\config\ajustes.json" -Raw -Encoding UTF8 | ConvertFrom-Json
    $claves = @{}
    try { $claves = Read-Claves (Get-CarpetasInstaladores $ajustes) }
    catch { [void][Windows.MessageBox]::Show("$($_.Exception.Message). Escribe las claves en la ventana.", 'Laboratorio de Sistemas', 'OK', 'Warning') }
    Show-Laboratorio $catalogo $ajustes $claves
} catch { [void][Windows.MessageBox]::Show($_.Exception.Message, 'Laboratorio de Sistemas', 'OK', 'Error') }
