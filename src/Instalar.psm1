Set-StrictMode -Version 2
Import-Module "$PSScriptRoot\Catalogo.psm1" -DisableNameChecking

$script:Codigos = @{
    0             = @('Instalado', '')
    3010          = @('Instalado', 'necesita reiniciar')
    1641          = @('Instalado', 'necesita reiniciar')
    (-1978334967) = @('Instalado', 'necesita reiniciar')
    (-1978335189) = @('YaEstaba', '')
    (-1978335135) = @('YaEstaba', '')
    (-1978335212) = @('Fallido', 'winget no encuentra este programa')
    (-1978335216) = @('Fallido', 'no hay instalador compatible con este equipo')
    (-1978335215) = @('Fallido', 'la huella del instalador no coincide')
    1602          = @('Fallido', 'instalacion cancelada')
    1603          = @('Fallido', 'error del instalador')
    1618          = @('Fallido', 'habia otra instalacion en curso')
    (-1978334974) = @('Fallido', 'habia otra instalacion en curso')
}

function New-Resultado($Nombre, $Estado, $Detalle = '', $Codigo = $null, $Reiniciar = $false) {
    [pscustomobject]@{ Nombre = $Nombre; Estado = $Estado; Codigo = $Codigo; Detalle = $Detalle; Reiniciar = [bool]$Reiniciar }
}

# Ejecuta sin ventana y con limite de tiempo. Al vencer cierra el proceso y sus hijos.
function Invoke-Proceso([string]$Ruta, [string]$Argumentos, [double]$Minutos = 30, [hashtable]$Entorno = @{}) {
    $i = New-Object Diagnostics.ProcessStartInfo $Ruta, $Argumentos
    $i.UseShellExecute = $false
    $i.CreateNoWindow = $true
    foreach ($k in $Entorno.Keys) { $i.EnvironmentVariables[$k] = $Entorno[$k] }
    $p = [Diagnostics.Process]::Start($i)
    if ($p.WaitForExit([int]($Minutos * 60000))) { return [pscustomobject]@{ Codigo = $p.ExitCode; Vencido = $false } }
    $k = New-Object Diagnostics.ProcessStartInfo "$env:SystemRoot\System32\taskkill.exe", "/PID $($p.Id) /T /F"
    $k.UseShellExecute = $false; $k.CreateNoWindow = $true
    [Diagnostics.Process]::Start($k).WaitForExit()
    [pscustomobject]@{ Codigo = $null; Vencido = $true }
}

# Descarga con limite de tiempo y dos reintentos. Devuelve $true si el archivo quedo completo.
function Save-Archivo([string]$Url, [string]$Destino, [double]$Minutos = 30) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    foreach ($intento in 1..3) {
        $w = New-Object Net.WebClient
        $w.Headers['User-Agent'] = 'PowerShell'
        try {
            $t = $w.DownloadFileTaskAsync($Url, $Destino)
            if ($t.Wait([int]($Minutos * 60000))) { return $true }
            $w.CancelAsync(); break
        } catch { Start-Sleep -Seconds 2 } finally { $w.Dispose() }
    }
    Remove-Item -LiteralPath $Destino -Force -ErrorAction SilentlyContinue
    $false
}

# Ejecuta y devuelve lo que imprimio el programa, con limite de tiempo.
function Invoke-Captura([string]$Ruta, [string]$Argumentos, [string]$Carpeta = $env:TEMP, [double]$Minutos = 2, [hashtable]$Entorno = @{}) {
    $i = New-Object Diagnostics.ProcessStartInfo $Ruta, $Argumentos
    $i.UseShellExecute = $false; $i.CreateNoWindow = $true; $i.WorkingDirectory = $Carpeta
    $i.RedirectStandardOutput = $true; $i.RedirectStandardError = $true; $i.RedirectStandardInput = $true
    foreach ($k in $Entorno.Keys) { $i.EnvironmentVariables[$k] = $Entorno[$k] }
    $p = [Diagnostics.Process]::Start($i)
    $p.StandardInput.Close()
    $o = $p.StandardOutput.ReadToEndAsync(); $e = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit([int]($Minutos * 60000))) {
        Invoke-Proceso "$env:SystemRoot\System32\taskkill.exe" "/PID $($p.Id) /T /F" 1 | Out-Null
        return [pscustomobject]@{ Codigo = $null; Texto = 'no respondio a tiempo' }
    }
    # Un proceso hijo puede dejar la salida abierta; no se espera para siempre.
    $texto = foreach ($t in $o, $e) { if ($t.Wait(5000)) { $t.Result } }
    [pscustomobject]@{ Codigo = $p.ExitCode; Texto = ($texto -join "`n").Trim() }
}

# Windows Installer solo admite una instalacion a la vez; espera a que se libere.
function Wait-InstaladorLibre([double]$Minutos = 10) {
    $fin = (Get-Date).AddMinutes($Minutos)
    while ((Get-Date) -lt $fin) {
        $m = $null
        if (-not [Threading.Mutex]::TryOpenExisting('Global\_MSIExecute', [ref]$m)) { return }
        $m.Dispose()
        Start-Sleep -Seconds 5
    }
}

# Como Invoke-Proceso, pero si otra instalacion lo impidio espera y reintenta una vez.
function Invoke-Instalador([string]$Ruta, [string]$Argumentos, [double]$Minutos) {
    $r = Invoke-Proceso $Ruta $Argumentos $Minutos
    if ($r.Codigo -in 1618, -1978334974) { Wait-InstaladorLibre; $r = Invoke-Proceso $Ruta $Argumentos $Minutos }
    $r
}

function ConvertTo-Resultado($Programa, $Salida) {
    if ($Salida.Vencido) { return New-Resultado $Programa.nombre 'Fallido' 'supero el tiempo limite; se cerro y se siguio con el siguiente' }
    $c = $Salida.Codigo
    $r = $script:Codigos[[int]$c]
    if (-not $r) { $r = @('Fallido', "codigo $c") }
    New-Resultado $Programa.nombre $r[0] $r[1] $c ($c -in 3010, 1641, -1978334967)
}

function Get-RutaWinget {
    $c = Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
    # La cuenta Administrador puede no tener el alias aunque winget este instalado en el equipo.
    Get-Item "$env:ProgramFiles\WindowsApps\Microsoft.DesktopAppInstaller_*_x64__8wekyb3d8bbwe\winget.exe" -ErrorAction SilentlyContinue |
        Sort-Object { $_.VersionInfo.FileVersionRaw } -Descending | Select-Object -First 1 -ExpandProperty FullName
}

function Test-Winget {
    $w = Get-RutaWinget
    if (-not $w) { return $false }
    try { (Invoke-Proceso $w '--version' 1).Codigo -eq 0 } catch { $false }
}

function Repair-Winget {
    if (Test-Winget) { return $true }
    try { Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe -ErrorAction Stop } catch { }
    if (Test-Winget) { return $true }
    $tmp = Join-Path $env:TEMP 'winget-lab.msixbundle'
    try {
        if ((Save-Archivo 'https://aka.ms/getwinget' $tmp 10) -and
            (Get-AuthenticodeSignature $tmp).Status -eq 'Valid') { Add-AppxPackage $tmp -ErrorAction Stop }
    } catch { } finally { Remove-Item $tmp -Force -ErrorAction SilentlyContinue }
    Test-Winget
}

function Test-Detectado($Programa) {
    foreach ($ruta in (Get-Campo $Programa 'detectar' @())) { if (Test-Path $ruta) { return $true } }
    $false
}

function Get-ArgumentosWinget($Programa, [string]$Alcance) {
    $a = "install --id `"$($Programa.id)`" -e --source winget --silent --accept-package-agreements --accept-source-agreements --disable-interactivity --no-upgrade"
    if ($Alcance -ne 'auto') { $a += " --scope $Alcance" }
    if (Get-Campo $Programa 'sinDependencias' $false) { $a += ' --skip-dependencies' }
    $cargas = @(Get-Campo $Programa 'cargas' @())
    if ($cargas) { $a += ' --override "--quiet --wait --norestart --includeRecommended ' + (($cargas | ForEach-Object { "--add $_" }) -join ' ') + '"' }
    $a
}

function Install-Winget($Programa, $Minutos) {
    $alcance = Get-Campo $Programa 'alcance' 'machine'
    if ($alcance -eq 'user') { return New-Resultado $Programa.nombre 'Omitido' 'se instala en la cuenta Lab Sistemas' }
    $w = Get-RutaWinget
    if (-not $w) { return New-Resultado $Programa.nombre 'Fallido' 'winget no esta disponible' }
    ConvertTo-Resultado $Programa (Invoke-Instalador $w (Get-ArgumentosWinget $Programa $alcance) $Minutos)
}

function Install-Local($Programa, [string[]]$Carpetas, $Minutos) {
    if (Test-Detectado $Programa) { return New-Resultado $Programa.nombre 'YaEstaba' }
    $ruta = Find-InstaladorLocal $Programa $Carpetas
    if (-not $ruta) { $ruta = Find-InstaladorEscritorio $Programa }
    $url = Get-Campo $Programa 'url'
    if (-not $ruta -and -not $url) { return New-Resultado $Programa.nombre 'Fallido' "falta el instalador: $($Programa.archivo -join ' o ')" }
    $bajado = $null
    try {
        if (-not $ruta) {
            $ruta = $bajado = Join-Path $env:TEMP ('lab-' + [guid]::NewGuid().ToString('N') + [IO.Path]::GetExtension($url))
            if (-not (Save-Archivo $url $bajado $Minutos)) { return New-Resultado $Programa.nombre 'Fallido' 'no se pudo descargar' }
            if ((Get-FileHash -LiteralPath $bajado -Algorithm SHA256).Hash -ne $Programa.sha256) { return New-Resultado $Programa.nombre 'Fallido' 'la huella del archivo no coincide; no se instalo' }
        }
        $r = ConvertTo-Resultado $Programa (Invoke-Instalador $ruta $Programa.argumentos $Minutos)
    } finally { if ($bajado) { Remove-Item -LiteralPath $bajado -Force -ErrorAction SilentlyContinue } }
    if ($r.Estado -eq 'Instalado' -and -not (Test-Detectado $Programa)) {
        return New-Resultado $Programa.nombre 'Fallido' 'el instalador termino, pero el programa no aparece' $r.Codigo
    }
    $r
}

function Install-Zip($Programa, [string[]]$Carpetas, $Minutos) {
    $n = $Programa.nombre
    $marca = Join-Path $Programa.destino '.lab-huella'
    if ((Test-Path -LiteralPath $marca) -and (Get-Content -LiteralPath $marca) -eq $Programa.sha256) { return New-Resultado $n 'YaEstaba' }
    $archivo = Split-Path $Programa.url -Leaf
    $tmp = Join-Path $env:TEMP ('lab-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory $tmp | Out-Null
    try {
        $origen = Find-InstaladorLocal ([pscustomobject]@{ archivo = $archivo }) $Carpetas
        if (-not $origen) {
            $origen = Join-Path $tmp $archivo
            if (-not (Save-Archivo $Programa.url $origen $Minutos)) { return New-Resultado $n 'Fallido' 'no se pudo descargar' }
        }
        if ((Get-FileHash -LiteralPath $origen -Algorithm SHA256).Hash -ne $Programa.sha256) { return New-Resultado $n 'Fallido' 'la huella del archivo no coincide; no se instalo' }

        $listo = Join-Path $tmp 'contenido'
        New-Item -ItemType Directory $listo | Out-Null
        $final = Get-Campo $Programa 'archivoFinal'
        if ($final) { Copy-Item -LiteralPath $origen (Join-Path $listo $final) }
        else {
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            [IO.Compression.ZipFile]::ExtractToDirectory($origen, $listo)
            $dentro = @(Get-ChildItem -LiteralPath $listo -Force)
            if ($dentro.Count -eq 1 -and $dentro[0].PSIsContainer) { $listo = $dentro[0].FullName }
        }
        $lanzador = Get-Campo $Programa 'lanzador'
        if ($lanzador) { Set-Content -LiteralPath (Join-Path $listo $lanzador.nombre) $lanzador.texto -Encoding ASCII }

        # robocopy hereda los permisos de la carpeta de destino, a diferencia de mover.
        # /MIR quita restos de la version anterior; "conservar" es para los que guardan datos dentro.
        $modo = if (Get-Campo $Programa 'conservar' $false) { '/E' } else { '/MIR' }
        $r = Invoke-Proceso "$env:SystemRoot\System32\robocopy.exe" "`"$listo`" `"$($Programa.destino)`" $modo /R:2 /W:2 /NFL /NDL /NJH /NJS" $Minutos
        if ($r.Vencido -or $r.Codigo -ge 8) { return New-Resultado $n 'Fallido' 'no se pudo copiar al destino' $r.Codigo }
        Set-Content -LiteralPath $marca $Programa.sha256 -Encoding ASCII
        New-Resultado $n 'Instalado' '' 0
    } finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}

function Install-Programa($Programa, [string[]]$Carpetas = @(), [double]$MinutosPorDefecto = 30) {
    if (Get-Campo $Programa 'manual' $false) { return New-Resultado $Programa.nombre 'Omitido' 'se instala a mano' }
    $min = Get-Campo $Programa 'minutos' $MinutosPorDefecto
    try {
        switch ($Programa.origen) {
            'winget' { Install-Winget $Programa $min }
            'local' { Install-Local $Programa $Carpetas $min }
            'zip' { Install-Zip $Programa $Carpetas $min }
        }
    } catch { New-Resultado $Programa.nombre 'Fallido' $_.Exception.Message }
}

Export-ModuleMember -Function *
