# Limpieza de fin de periodo. Solo se borra lo marcado como Limpiar, y solo despues de confirmar.
$script:Siempre = 'LabInstaladores', 'desktop.ini', 'Thumbs.db'
$script:Xampp = 'dashboard', 'img', 'webalizer', 'xampp', 'index.php', 'favicon.ico', 'applications.html', 'bitnami.css'
$script:Disco = 'Windows', 'Windows.old', 'Program Files', 'Program Files (x86)', 'ProgramData', 'Users', 'PerfLogs', 'Recovery', 'System Volume Information',
    '$Recycle.Bin', '$WinREAgent', '$SysReset', 'Documents and Settings', 'Config.Msi', 'MSOCache', 'inetpub', 'Intel', 'AMD', 'NVIDIA', 'Drivers', 'Dell', 'HP', 'SWSetup', 'OneDriveTemp',
    'Lab', 'app', 'xampp', 'oraclexe', 'SQL2022', 'msys64', 'tools', 'ghcup', 'cabal', 'intelFPGA_lite', 'altera_lite',
    'pagefile.sys', 'hiberfil.sys', 'swapfile.sys', 'DumpStack.log', 'DumpStack.log.tmp', 'bootmgr', 'BOOTNXT', 'Boot', 'EFI'

# Lo que hay directamente en una carpeta, sin seguir enlaces: podrian llevar a archivos de otra persona.
function Get-Contenido([string]$Carpeta, [string[]]$Excluir = @()) {
    $d = Get-Item -LiteralPath $Carpeta -Force -ErrorAction SilentlyContinue
    if (-not $d -or $d.LinkType) { return }
    Get-ChildItem -LiteralPath $Carpeta -Force -ErrorAction SilentlyContinue | Where-Object { -not $_.LinkType -and $_.Name -notin $Excluir }
}

function Measure-Elemento($Elemento) {
    [long]$bytes = 0; $fecha = $Elemento.LastWriteTime
    $cola = New-Object Collections.Queue; $cola.Enqueue($Elemento)
    while ($cola.Count) {
        $x = $cola.Dequeue()
        if ($x.PSIsContainer) { foreach ($h in (Get-Contenido $x.FullName)) { $cola.Enqueue($h) } }
        else { $bytes += $x.Length; if ($x.LastWriteTime -gt $fecha) { $fecha = $x.LastWriteTime } }
    }
    [pscustomobject]@{ MB = [Math]::Round($bytes / 1MB, 1); Fecha = $fecha }
}

function Get-PlanLimpieza([string]$Perfil, [string]$Disco = $env:SystemDrive) {
    if (-not $Perfil -or -not (Test-Path -LiteralPath $Perfil -PathType Container)) { throw "La carpeta de la cuenta de alumnos no existe: $Perfil" }
    $zonas = @()
    foreach ($n in 'Desktop', 'Documents', 'Downloads', 'Pictures', 'Videos', 'Music', 'source', 'eclipse-workspace', 'workspace', 'IdeaProjects', 'PycharmProjects', 'StudioProjects', 'VirtualBox VMs') {
        $zonas += [pscustomobject]@{ Lugar = $n; Carpeta = "$Perfil\$n"; Excluir = $script:Siempre; Accion = 'Limpiar' }
    }
    foreach ($o in @(Get-Contenido $Perfil | Where-Object { $_.PSIsContainer -and $_.Name -like 'OneDrive*' })) {
        $zonas += [pscustomobject]@{ Lugar = $o.Name; Carpeta = $o.FullName; Excluir = $script:Siempre; Accion = 'Revisar' }
    }
    foreach ($n in 'Documents', 'Downloads', 'Pictures', 'Videos', 'Music') {
        $zonas += [pscustomobject]@{ Lugar = "Publico\$n"; Carpeta = "$Disco\Users\Public\$n"; Excluir = $script:Siempre; Accion = 'Limpiar' }
    }
    $zonas += [pscustomobject]@{ Lugar = 'htdocs'; Carpeta = "$Disco\xampp\htdocs"; Excluir = $script:Xampp; Accion = 'Limpiar' }
    $zonas += [pscustomobject]@{ Lugar = 'Disco'; Carpeta = "$Disco\"; Excluir = $script:Disco; Accion = 'Revisar' }
    foreach ($z in $zonas) {
        foreach ($e in (Get-Contenido $z.Carpeta $z.Excluir)) {
            if ($e.Extension -in '.lnk', '.url') { continue }
            $m = Measure-Elemento $e
            [pscustomobject]@{ Accion = $z.Accion; Lugar = $z.Lugar; Nombre = $e.Name; MB = $m.MB; Modificado = $m.Fecha; Ruta = $e.FullName }
        }
    }
}

# Borra sin seguir enlaces: de un enlace se quita el enlace, nunca lo que hay al otro lado.
# Devuelve lo que no se pudo borrar, normalmente porque esta abierto.
function Remove-Arbol([string]$Ruta) {
    try {
        $a = [IO.File]::GetAttributes($Ruta)
        $esCarpeta = [bool]($a -band [IO.FileAttributes]::Directory)
        if ($esCarpeta -and -not ($a -band [IO.FileAttributes]::ReparsePoint)) {
            foreach ($h in [IO.Directory]::GetFileSystemEntries($Ruta)) { Remove-Arbol $h }
        }
        if ($a -band [IO.FileAttributes]::ReadOnly) { [IO.File]::SetAttributes($Ruta, [IO.FileAttributes]::Normal) }
        if ($esCarpeta) { [IO.Directory]::Delete($Ruta, $false) } else { [IO.File]::Delete($Ruta) }
    } catch { $Ruta }
}

# La cuenta que tiene abierto el escritorio, aunque la ventana se haya autorizado con Administrador.
function Get-PerfilSesion {
    $sesion = [Diagnostics.Process]::GetCurrentProcess().SessionId
    $p = Get-CimInstance Win32_Process -Filter "Name='explorer.exe' AND SessionId=$sesion" | Select-Object -First 1
    if (-not $p) { throw 'No se encontro la sesion abierta' }
    $sid = (Invoke-CimMethod -InputObject $p -MethodName GetOwnerSid).Sid
    (Get-CimInstance Win32_UserProfile -Filter "SID='$sid'").LocalPath
}

function Start-Limpieza([string]$Perfil, [string]$Disco, [scriptblock]$Confirmar, [scriptblock]$Avisar) {
    $plan = @(Get-PlanLimpieza $Perfil $Disco | Where-Object Accion -eq 'Limpiar')
    if (-not $plan) { & $Avisar 'No hay nada que limpiar.'; return }
    $gb = ($plan | Measure-Object MB -Sum).Sum / 1024
    $lugares = ($plan | Group-Object Lugar | ForEach-Object { "  - $($_.Name): $($_.Count)" }) -join "`n"
    $si = & $Confirmar ("Se borraran {0} elementos ({1:N1} GB) de:`n{2}`n`n{3}`n`nEsto no se puede deshacer. Continuar?" -f $plan.Count, $gb, $Perfil, $lugares)
    if ($si -ne $true) { return }
    $mal = @($plan | Where-Object { @(Remove-Arbol "\\?\$($_.Ruta)").Count })
    $texto = 'Limpieza terminada: {0} elementos borrados.' -f ($plan.Count - $mal.Count)
    if ($mal) { $texto += "`n`n$($mal.Count) no se pudieron borrar por completo. Cierra los programas abiertos y repite:`n" + (($mal | Select-Object -First 10 | ForEach-Object { "  - $($_.Ruta)" }) -join "`n") }
    & $Avisar $texto
}

Export-ModuleMember -Function Get-PlanLimpieza, Get-PerfilSesion, Start-Limpieza
