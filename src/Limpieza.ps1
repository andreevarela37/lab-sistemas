# Lo abre el boton Limpieza de la ventana: pregunta y borra los archivos de la cuenta con la sesion abierta.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework
# Los mensajes necesitan una ventana encima de las demas; si no, quedarian ocultos.
$encima = New-Object Windows.Window -Property @{ Topmost = $true; ShowInTaskbar = $false; WindowStyle = 'None'; AllowsTransparency = $true; Opacity = 0; Width = 1; Height = 1; WindowStartupLocation = 'CenterScreen' }
$encima.Show()
try {
    Import-Module "$PSScriptRoot\Limpiar.psm1" -DisableNameChecking
    Start-Limpieza (Get-PerfilSesion) $env:SystemDrive {
        param($t) [Windows.MessageBox]::Show($encima, $t, 'Limpieza', 'YesNo', 'Warning', 'No') -eq 'Yes'
    } { param($t) [void][Windows.MessageBox]::Show($encima, $t, 'Limpieza', 'OK', 'Information') }
} catch { [void][Windows.MessageBox]::Show($encima, $_.Exception.Message, 'Limpieza', 'OK', 'Error') }
finally { $encima.Close() }
