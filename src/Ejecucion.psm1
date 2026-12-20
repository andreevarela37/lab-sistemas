Set-StrictMode -Version 2
foreach ($m in 'Catalogo', 'Instalar', 'Entorno', 'UsuarioLab', 'BasesDatos', 'Pruebas') { Import-Module "$PSScriptRoot\$m.psm1" -DisableNameChecking }

function Test-Administrador {
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
function Test-Internet {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    try {
        $r = [Net.WebRequest]::Create('https://cdn.winget.microsoft.com/cache/source.msix'); $r.Method = 'HEAD'; $r.Timeout = 15000
        $r.GetResponse().Close(); $true
    } catch { $false }
}
function Get-EspacioLibreGB { [math]::Floor((New-Object IO.DriveInfo $env:SystemDrive).AvailableFreeSpace / 1GB) }

# Agrega lo que cada programa requiere, en el orden del catalogo.
function Add-Requisitos($Catalogo, [string[]]$Nombres) {
    $todos = @(Get-TodosLosProgramas $Catalogo)
    $elegidos = New-Object Collections.Generic.HashSet[string]
    $cola = New-Object Collections.Queue
    foreach ($n in $Nombres) { $cola.Enqueue($n) }
    while ($cola.Count) {
        $n = $cola.Dequeue()
        if (-not $elegidos.Add($n)) { continue }
        foreach ($p in ($todos | Where-Object nombre -eq $n)) { foreach ($r in (Get-Campo $p 'requiere' @())) { $cola.Enqueue($r) } }
    }
    Get-Seleccion $Catalogo @($elegidos)
}

# Programas cuyo instalador no esta en ningun sitio y que tampoco se pueden descargar.
function Get-Faltantes($Programas, [string[]]$Carpetas) {
    foreach ($p in $Programas) {
        if ($p.origen -ne 'local' -or (Get-Campo $p 'url') -or (Get-Campo $p 'manual' $false)) { continue }
        if (-not (Test-Detectado $p) -and -not (Find-InstaladorLocal $p $Carpetas) -and -not (Find-InstaladorEscritorio $p)) { $p }
    }
}

# Todo lo que podria necesitar a una persona se revisa aqui, antes de empezar.
function Test-Previo($Seleccion, $Ajustes) {
    $avisos = @(); $bloqueos = @()
    if (-not (Test-Administrador)) { $bloqueos += 'Hace falta ejecutar como administrador' }
    if (-not (Test-Internet)) { $bloqueos += 'No hay conexion a Internet' }
    $libre = Get-EspacioLibreGB
    if ($libre -lt $Ajustes.espacioMinimoGB) { $bloqueos += "Quedan $libre GB libres; hacen falta al menos $($Ajustes.espacioMinimoGB) GB" }
    if (@($Seleccion | Where-Object origen -eq 'winget') -and -not (Repair-Winget)) { $bloqueos += 'winget no funciona en esta cuenta y no se pudo reparar' }
    $carpetas = Get-CarpetasInstaladores $Ajustes
    foreach ($p in (Get-Faltantes $Seleccion $carpetas)) { $avisos += "$($p.nombre): falta el instalador ($($p.archivo -join ' o ')); se omitira" }
    if (-not (Test-CuentaLocal $Ajustes.usuarioAlumno)) { $avisos += "No existe la cuenta '$($Ajustes.usuarioAlumno)'; no se configuraran las extensiones" }
    [pscustomobject]@{ Avisos = $avisos; Bloqueos = $bloqueos }
}

function Set-Suspension([bool]$Evitar) {
    if (-not ('Lab.Energia' -as [type])) {
        Add-Type -Namespace Lab -Name Energia -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint e);'
    }
    [void][Lab.Energia]::SetThreadExecutionState($(if ($Evitar) { 2147483649 } else { 2147483648 }))
}

# Complementos de Eclipse, por ejemplo WindowBuilder.
function Install-Complementos($Programa) {
    $ids = @(Get-Campo $Programa 'complementos' @())
    if (-not $ids) { return }
    $n = "Complementos de $($Programa.nombre)"
    $ec = Resolve-RutaLab "$env:ProgramFiles\WinGet\Packages\EclipseFoundation.Eclipse.Java_*\eclipse\eclipsec.exe"
    if (-not $ec) { return New-Resultado $n 'Fallido' 'no se encontro Eclipse' }
    $sitios = 'https://download.eclipse.org/windowbuilder/updates/release/latest/,https://download.eclipse.org/releases/latest/'
    $r = Invoke-Proceso $ec "-nosplash -application org.eclipse.equinox.p2.director -repository $sitios -installIU $($ids -join ',')" 20
    ConvertTo-Resultado ([pscustomobject]@{ nombre = $n }) $r
}

function Install-Uno($Programa, $Ajustes, $Claves, $Carpetas) {
    $clave = Get-Campo $Programa 'pideClave'
    $r = if ((Get-Campo $Programa 'especial') -eq 'oracle') { Install-Oracle $Programa $Claves[$clave] $Carpetas (Get-Campo $Programa 'minutos' 90) }
         else { Install-Programa $Programa $Carpetas $Ajustes.minutosPorPrograma }
    if ($r.Estado -in 'Instalado', 'YaEstaba') {
        $avisos = @(Set-EntornoPrograma $Programa) + @(foreach ($a in (Get-Campo $Programa 'accesos' @())) { New-Acceso $a })
        if ($avisos) { $r.Detalle = (@($r.Detalle) + $avisos | Where-Object { $_ }) -join '; ' }
    }
    $servicio = Get-Campo $Programa 'servicio'
    if ($servicio -and $r.Estado -in 'Instalado', 'YaEstaba' -and -not (Get-Service $servicio.nombre -ErrorAction SilentlyContinue)) {
        $r.Detalle = (@($r.Detalle, $servicio.aviso) | Where-Object { $_ }) -join '; '
    }
    $r
    if ($r.Estado -notin 'Instalado', 'YaEstaba') { return }
    if ((Get-Campo $Programa 'especial') -eq 'oracle') { Repair-ListenerOracle -Sid $Programa.oracle.sid }
    if (Get-Campo $Programa 'protegido') {
        try { Protect-Carpeta $Programa.protegido } catch { New-Resultado "Permisos de $($Programa.nombre)" 'Fallido' $_.Exception.Message }
    }
    Install-Complementos $Programa
    if ($clave -and $clave -ne 'SYSTEM' -and $Claves[$clave]) { Set-ClaveMotor $clave $Claves[$clave] }
    if ((Get-Campo $Programa 'especial') -eq 'sqlserver') {
        try { Grant-AccesoSql $Ajustes.usuarioAlumno } catch { New-Resultado "Acceso de $($Ajustes.usuarioAlumno) a SQL Server" 'Fallido' $_.Exception.GetBaseException().Message }
    }
}

# Actualiza los programas pendientes con lo que paso en la cuenta Lab Sistemas y resume el resto.
function Merge-ResultadoUsuario($Resultados, $Programas, $Usuario) {
    foreach ($p in $Programas) {
        $r = $Resultados | Where-Object Nombre -eq $p.nombre | Select-Object -First 1
        if (-not $r) { continue }
        if ("app:$($p.id)" -in $Usuario.hechos) { $r.Estado = 'Instalado'; $r.Detalle = 'en la cuenta Lab Sistemas' }
        elseif ("app:$($p.id)" -in $Usuario.fallidos) { $r.Estado = 'Fallido'; $r.Detalle = 'no se pudo instalar en la cuenta Lab Sistemas' }
    }
    $mal = @($Usuario.fallidos | Where-Object { $_ -notlike 'app:*' } | ForEach-Object { $_ -replace '^\w+:', '' })
    $bien = @($Usuario.hechos | Where-Object { $_ -notlike 'app:*' }).Count
    New-Resultado 'Extensiones y herramientas de Lab Sistemas' $(if ($mal) { 'Fallido' } else { 'Instalado' }) $(if ($mal) { "fallaron: $($mal -join ', ')" } else { "$bien listas" })
}

function Invoke-Laboratorio {
    param($Catalogo, $Seleccion, $Ajustes, [hashtable]$Claves = @{}, [switch]$TodasLasExtensiones, [scriptblock]$AlProgresar, [string]$Registros = "$PSScriptRoot\..\registros")
    $res = New-Object Collections.ArrayList
    $total = @($Seleccion).Count + 2
    $hecho = 0
    $avisar = { param($texto) if ($AlProgresar) { & $AlProgresar ([pscustomobject]@{ Hecho = $hecho; Total = $total; Texto = $texto; Resultados = $res.ToArray() }) } }
    $paso = { param($nombre, $accion) try { & $accion | ForEach-Object { if ($_) { [void]$res.Add($_) } } } catch { [void]$res.Add((New-Resultado $nombre 'Fallido' $_.Exception.GetBaseException().Message)) } }
    Set-Suspension $true
    try {
        $carpetas = Get-CarpetasInstaladores $Ajustes
        foreach ($p in $Seleccion) {
            & $avisar "Instalando $($p.nombre)..."
            & $paso $p.nombre { Install-Uno $p $Ajustes $Claves $carpetas }
            $hecho++
        }
        & $avisar 'Instalando extensiones y configurando Lab Sistemas...'
        & $paso 'Variables de entorno' { Send-CambioEntorno; Update-EntornoSesion }
        & $paso 'Cuenta de alumnos' {
            $ext = @(if ('Visual Studio Code' -in $Seleccion.nombre) { ($Catalogo.extensionesVSCode | Where-Object { $TodasLasExtensiones -or $_.base }).id })
            $npm = @($Seleccion | ForEach-Object { Get-Campo $_ 'npm' @() })
            $propios = @($Seleccion | Where-Object { (Get-Campo $_ 'alcance') -eq 'user' })
            $tarea = Register-TareaUsuario -Usuario $Ajustes.usuarioAlumno -Extensiones $ext -Programas $propios -Npm $npm -Rutas @($Seleccion | ForEach-Object { Get-Campo $_ 'pathUsuario' @() })
            if (-not $tarea -or $tarea.Estado -ne 'Instalado') { return $tarea }
            $hechoUsuario = Start-TareaUsuario $Ajustes.usuarioAlumno
            if ($hechoUsuario) { Merge-ResultadoUsuario $res $propios $hechoUsuario } else { $tarea }
        }
        $hecho++
        & $avisar 'Probando lenguajes y bases de datos...'
        & $paso 'Pruebas' { Test-Lenguajes $Seleccion $Claves }
        $hecho++
    } finally { Set-Suspension $false }

    $orden = @{ 'Fallido' = 0; 'No funciona' = 1; 'Omitido' = 2 }
    $final = @($res | Sort-Object { if ($orden.ContainsKey($_.Estado)) { $orden[$_.Estado] } else { 3 } })
    New-Item -ItemType Directory -Force $Registros | Out-Null
    $final | Export-Csv -LiteralPath (Join-Path $Registros "$(Get-Date -Format yyyyMMdd-HHmmss)-$env:COMPUTERNAME.csv") -NoTypeInformation -Encoding UTF8
    & $avisar 'Terminado'
    $final
}

Export-ModuleMember -Function *
