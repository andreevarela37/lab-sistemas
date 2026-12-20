# La ejecuta Windows al iniciar sesion la cuenta de alumnos, sin permisos de administrador.
param([Parameter(Mandatory)][string]$Pendientes)
Import-Module "$PSScriptRoot\UsuarioLab.psm1" -DisableNameChecking
$p = Get-Content -LiteralPath $Pendientes -Raw -Encoding UTF8 | ConvertFrom-Json
Invoke-PendientesUsuario $p "$env:LOCALAPPDATA\LabSistemas\resultado.json" | Out-Null
