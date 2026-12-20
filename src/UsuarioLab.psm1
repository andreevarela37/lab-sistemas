Set-StrictMode -Version 2
Import-Module "$PSScriptRoot\Catalogo.psm1" -DisableNameChecking
Import-Module "$PSScriptRoot\Instalar.psm1" -DisableNameChecking
Import-Module "$PSScriptRoot\Entorno.psm1" -DisableNameChecking

$script:Tarea = 'LabSistemas - configurar cuenta'

function Test-CuentaLocal([string]$Usuario) { [bool](Get-LocalUser -Name $Usuario -ErrorAction SilentlyContinue) }

# Deja preparado lo personal del alumno; se aplica solo cuando esa cuenta inicia sesion.
function Register-TareaUsuario([string]$Usuario, [string[]]$Extensiones, $Programas, [string[]]$Npm, [string[]]$Rutas = @(), [string]$Carpeta = "$PSScriptRoot\..\usuario") {
    $n = "Configuracion de $Usuario"
    if (-not (Test-CuentaLocal $Usuario)) { return New-Resultado $n 'Fallido' "no existe la cuenta '$Usuario'; corrige usuarioAlumno en config\ajustes.json" }
    New-Item -ItemType Directory -Force $Carpeta | Out-Null
    $json = Join-Path (Resolve-Path -LiteralPath $Carpeta).ProviderPath 'pendientes.json'
    [pscustomobject]@{ extensiones = @($Extensiones); programas = @($Programas); npm = @($Npm); rutas = @($Rutas) } |
        ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $json -Encoding UTF8

    $cuenta = "$env:COMPUTERNAME\$Usuario"
    $script = (Resolve-Path "$PSScriptRoot\TareaUsuario.ps1").ProviderPath
    $accion = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" `
        -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$script`" -Pendientes `"$json`""
    $alIniciar = New-ScheduledTaskTrigger -AtLogOn -User $cuenta
    $quien = New-ScheduledTaskPrincipal -UserId $cuenta -LogonType Interactive -RunLevel Limited
    $ajustes = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 3)
    Register-ScheduledTask -TaskName $script:Tarea -Action $accion -Trigger $alIniciar -Principal $quien -Settings $ajustes -Force -ErrorAction Stop | Out-Null
    New-Resultado $n 'Instalado' "se completara cuando $Usuario inicie sesion"
}

function Get-DuenoProceso($Proceso) {
    $d = Invoke-CimMethod -InputObject $Proceso -MethodName GetOwner -ErrorAction SilentlyContinue
    if ($d) { Get-Campo $d 'User' }
}

function Test-SesionAbierta([string]$Usuario) {
    foreach ($p in (Get-CimInstance Win32_Process -Filter "Name='explorer.exe'")) {
        if ((Get-DuenoProceso $p) -eq $Usuario) { return $true }
    }
    $false
}

function Get-PerfilDe([string]$Usuario) {
    $sid = (Get-LocalUser -Name $Usuario).SID.Value
    (Get-CimInstance Win32_UserProfile -Filter "SID='$sid'").LocalPath
}

# Lo normal es ejecutar todo desde Lab Sistemas: con su sesion abierta se configura ya y se espera el resultado.
# Sin sesion abierta no devuelve nada, y la tarea corre en el siguiente inicio.
function Start-TareaUsuario([string]$Usuario, [double]$Minutos = 90) {
    if (-not (Test-SesionAbierta $Usuario)) { return }
    $inicio = (Get-Date).AddSeconds(-2)
    $fin = (Get-Date).AddMinutes($Minutos)
    Start-ScheduledTask -TaskName $script:Tarea -ErrorAction Stop
    do { Start-Sleep -Seconds 5 } while ((Get-Date) -lt $fin -and "$((Get-ScheduledTask -TaskName $script:Tarea).State)" -eq 'Running')
    $f = Get-Item -LiteralPath (Join-Path (Get-PerfilDe $Usuario) 'AppData\Local\LabSistemas\resultado.json') -ErrorAction SilentlyContinue
    if ($f -and $f.LastWriteTime -ge $inicio) { Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json }
}

function Get-RutaCode { Resolve-RutaLab "$env:ProgramFiles\Microsoft VS Code\bin\code.cmd" }

function Invoke-Cmd([string]$Ruta, [string]$Argumentos, [double]$Minutos) {
    $r = Invoke-Proceso "$env:SystemRoot\System32\cmd.exe" "/d /s /c `"`"$Ruta`" $Argumentos`"" $Minutos
    (-not $r.Vencido) -and $r.Codigo -eq 0
}

# Instala lo que falte en el perfil actual. Lo fallido se reintenta en el siguiente inicio.
function Invoke-PendientesUsuario($Pendientes, [string]$RutaEstado) {
    $hechos = New-Object Collections.ArrayList
    if (Test-Path -LiteralPath $RutaEstado) {
        try { foreach ($h in (Get-Content -LiteralPath $RutaEstado -Raw -Encoding UTF8 | ConvertFrom-Json).hechos) { [void]$hechos.Add($h) } } catch { }
    }
    $fallidos = New-Object Collections.ArrayList
    New-Item -ItemType Directory -Force (Split-Path $RutaEstado) | Out-Null
    $guardar = { [pscustomobject]@{ fecha = (Get-Date -Format s); hechos = @($hechos); fallidos = @($fallidos) } | ConvertTo-Json | Set-Content -LiteralPath $RutaEstado -Encoding UTF8 }
    # Se guarda tras cada elemento: el alumno puede cerrar sesion en cualquier momento.
    $anotar = { param($clave, $bien) if ($bien) { [void]$hechos.Add($clave) } else { [void]$fallidos.Add($clave) }; & $guardar }

    $ext = @($Pendientes.extensiones | Where-Object { $_ -and "ext:$_" -notin $hechos })
    if ($ext) {
        $code = Get-RutaCode
        $uno = { param($id) "--install-extension $id" }
        $todas = [bool]$code -and (Invoke-Cmd $code (($ext | ForEach-Object { & $uno $_ }) -join ' ') 60)
        foreach ($e in $ext) { & $anotar "ext:$e" ($todas -or ($code -and (Invoke-Cmd $code (& $uno $e) 10))) }
    }

    $npm = @($Pendientes.npm | Where-Object { $_ -and "npm:$_" -notin $hechos })
    if ($npm) {
        $ruta = Resolve-RutaLab "$env:ProgramFiles\nodejs\npm.cmd"
        foreach ($m in $npm) { & $anotar "npm:$m" ($ruta -and (Invoke-Cmd $ruta "install -g $m" 15)) }
        if (Test-Path "$env:APPDATA\npm") {
            Set-EntornoPrograma ([pscustomobject]@{ nombre = 'npm'; path = @("$env:APPDATA\npm") }) 'HKCU:\Environment' (Split-Path $RutaEstado) | Out-Null
        }
    }

    foreach ($p in @($Pendientes.programas | Where-Object { $_ -and "app:$($_.id)" -notin $hechos })) {
        $w = Get-RutaWinget
        $bien = $w -and (ConvertTo-Resultado $p (Invoke-Proceso $w (Get-ArgumentosWinget $p 'auto') 30)).Estado -ne 'Fallido'
        & $anotar "app:$($p.id)" $bien
    }

    $rutas = @(Get-Campo $Pendientes 'rutas' @() | Where-Object { $_ })
    if ($rutas) { Set-EntornoPrograma ([pscustomobject]@{ nombre = 'alumno'; path = $rutas }) 'HKCU:\Environment' (Split-Path $RutaEstado) | Out-Null }
    & $guardar
    [pscustomobject]@{ hechos = @($hechos); fallidos = @($fallidos) }
}

Export-ModuleMember -Function *
