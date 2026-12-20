# Simulacion de la limpieza de fin de periodo: solo lee y lista. Aqui no se borra nada.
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

Export-ModuleMember -Function Get-PlanLimpieza
