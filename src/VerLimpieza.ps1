# Muestra que se limpiaria al final del periodo. Solo mira: no borra ni mueve nada. Lo abre el boton de la ventana.
param([string]$Perfil)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationFramework
function Show-Aviso([string]$Texto, [string]$Icono = 'Information') { [void][Windows.MessageBox]::Show($Texto, 'Archivos de alumnos', 'OK', $Icono) }
try {
    Import-Module "$PSScriptRoot\Limpiar.psm1", "$PSScriptRoot\UsuarioLab.psm1" -DisableNameChecking
    if (-not $Perfil) {
        $cuenta = (Get-Content "$PSScriptRoot\..\config\ajustes.json" -Raw -Encoding UTF8 | ConvertFrom-Json).usuarioAlumno
        try { $Perfil = Get-PerfilDe $cuenta } catch { Show-Aviso "Esta PC no tiene la cuenta '$cuenta'. No se reviso nada."; return }
        if (-not $Perfil) { Show-Aviso "Nadie ha entrado todavia en '$cuenta': no hay archivos que revisar."; return }
    }
    $plan = @(Get-PlanLimpieza $Perfil)
    if (-not $plan) { Show-Aviso 'No hay archivos de alumnos.'; return }
    $limpiar = @($plan | Where-Object Accion -eq 'Limpiar')
    $gb = ($limpiar | Measure-Object MB -Sum).Sum / 1024
    $titulo = 'SOLO LISTA, no se borra nada: {0} para limpiar ({1:N1} GB), {2} para revisar' -f $limpiar.Count, $gb, ($plan.Count - $limpiar.Count)
    $plan | Sort-Object Accion, Lugar, Nombre | Out-GridView -Title $titulo -Wait
} catch { Show-Aviso $_.Exception.Message 'Error' }
