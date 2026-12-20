Set-StrictMode -Version 2
Import-Module "$PSScriptRoot\Catalogo.psm1" -DisableNameChecking
Import-Module "$PSScriptRoot\Instalar.psm1" -DisableNameChecking
Import-Module "$PSScriptRoot\Entorno.psm1" -DisableNameChecking

function ConvertTo-Texto([securestring]$Clave) { (New-Object Net.NetworkCredential '', $Clave).Password }

function Read-Claves([string[]]$Carpetas) {
    $claves = @{}
    foreach ($c in $Carpetas) {
        if (-not $c) { continue }
        $f = [IO.Path]::Combine($c, 'claves.json')
        if (-not (Test-Path -LiteralPath $f -ErrorAction SilentlyContinue)) { continue }
        # El error original de ConvertFrom-Json incluye el texto, es decir, las claves.
        $j = try { Get-Content -LiteralPath $f -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $null }
        if (-not $j) { throw "$f no es valido; revisa comas y comillas" }
        foreach ($p in $j.PSObject.Properties) {
            if ($p.Value) { $claves[$p.Name] = ConvertTo-SecureString $p.Value -AsPlainText -Force }
        }
        break
    }
    $claves
}

# --- SQL Server ---
function Get-InstanciaSql {
    $raiz = 'HKLM:\SOFTWARE\Microsoft\Microsoft SQL Server'
    $k = Get-Item "$raiz\Instance Names\SQL" -ErrorAction SilentlyContinue
    if (-not $k -or -not $k.ValueCount) { return }
    $n = if ('SQLEXPRESS' -in $k.GetValueNames()) { 'SQLEXPRESS' } else { $k.GetValueNames()[0] }
    $defecto = $n -eq 'MSSQLSERVER'
    [pscustomobject]@{
        Nombre   = $n
        Servidor = if ($defecto) { '.' } else { ".\$n" }
        Servicio = if ($defecto) { $n } else { "MSSQL`$$n" }
        Registro = "$raiz\$($k.GetValue($n))\MSSQLServer"
    }
}

function Invoke-Sql([string]$Servidor, [string]$Consulta) {
    $c = New-Object Data.SqlClient.SqlConnection "Server=$Servidor;Integrated Security=true;Connect Timeout=30"
    try { $c.Open(); $q = $c.CreateCommand(); $q.CommandText = $Consulta; $q.ExecuteScalar() } finally { $c.Dispose() }
}

function Enable-ModoMixto($Instancia) {
    if ((Get-ItemProperty $Instancia.Registro).LoginMode -eq 2) { return }
    Set-ItemProperty $Instancia.Registro LoginMode 2 -Type DWord
    Restart-Service $Instancia.Servicio -Force -ErrorAction Stop
}

function Set-ClaveSa([securestring]$Clave) {
    $i = Get-InstanciaSql
    if (-not $i) { return New-Resultado 'Clave de sa' 'Fallido' 'no se encontro SQL Server' }
    $literal = (ConvertTo-Texto $Clave).Replace("'", "''")
    Invoke-Sql $i.Servidor "ALTER LOGIN sa WITH PASSWORD = N'$literal'; ALTER LOGIN sa ENABLE" | Out-Null
    Enable-ModoMixto $i
    New-Resultado 'Clave de sa' 'Instalado'
}

# Permite a la cuenta de alumnos entrar con autenticacion de Windows y crear sus bases.
function Grant-AccesoSql([string]$Usuario) {
    $i = Get-InstanciaSql
    if (-not $i) { return }
    $cuenta = "$env:COMPUTERNAME\$Usuario"
    $l = $cuenta.Replace("'", "''"); $q = $cuenta.Replace(']', ']]')
    Invoke-Sql $i.Servidor "IF SUSER_ID(N'$l') IS NULL CREATE LOGIN [$q] FROM WINDOWS; ALTER SERVER ROLE dbcreator ADD MEMBER [$q]" | Out-Null
}

# --- PostgreSQL ---
function Get-RutaPsql { Resolve-RutaLab "$env:ProgramFiles\PostgreSQL\*\bin\psql.exe" }

function Set-ClavePostgres([securestring]$Clave) {
    $psql = Get-RutaPsql
    if (-not $psql) { return New-Resultado 'Clave de postgres' 'Fallido' 'no se encontro PostgreSQL' }
    $nueva = ConvertTo-Texto $Clave
    $sql = Join-Path $env:TEMP "lab-$([guid]::NewGuid().ToString('N')).sql"
    Set-Content -LiteralPath $sql "\getenv nueva LAB_CLAVE`nALTER USER postgres PASSWORD :'nueva';" -Encoding ASCII
    try {
        # Primero la clave inicial del instalador; si ya se habia cambiado, la nueva.
        foreach ($actual in 'postgres', $nueva) {
            $r = Invoke-Proceso $psql "-w -h localhost -U postgres -v ON_ERROR_STOP=1 -q -f `"$sql`"" 2 @{ PGPASSWORD = $actual; LAB_CLAVE = $nueva }
            if (-not $r.Vencido -and $r.Codigo -eq 0) { return New-Resultado 'Clave de postgres' 'Instalado' }
        }
        New-Resultado 'Clave de postgres' 'Fallido' 'PostgreSQL no acepto la clave inicial ni la nueva'
    } finally { Remove-Item -LiteralPath $sql -Force -ErrorAction SilentlyContinue }
}

function Set-ClaveMotor([string]$Motor, [securestring]$Clave) {
    try {
        switch ($Motor) {
            'sa' { Set-ClaveSa $Clave }
            'postgres' { Set-ClavePostgres $Clave }
        }
    } catch {
        # El mensaje original podria contener la consulta con la clave.
        New-Resultado "Clave de $Motor" 'Fallido' "no se pudo cambiar la clave ($($_.Exception.GetBaseException().GetType().Name)); revisa que cumpla la politica de Windows"
    }
}

# --- Oracle ---
function Get-VariableEquipo([string]$Nombre) { [Environment]::GetEnvironmentVariable($Nombre, 'Machine') }

function Test-OracleListo([string]$Sid = 'FREE') { [bool](Get-Service "OracleService$Sid" -ErrorAction SilentlyContinue | Where-Object Status -eq 'Running') }

function Edit-Respuesta([string[]]$Lineas, [hashtable]$Valores) {
    $pendientes = @{} + $Valores
    foreach ($l in $Lineas) {
        if ($l -match '^\s*([A-Z_]+)\s*=' -and $pendientes.ContainsKey($Matches[1])) {
            $k = $Matches[1]; "$k=$($pendientes[$k])"; $pendientes.Remove($k)
        } else { $l }
    }
    foreach ($k in $pendientes.Keys) { "$k=$($pendientes[$k])" }
}

# Codigo final del registro de Windows Installer, o nada si aun no termina.
function Get-FinMsi([string]$Registro) {
    if (-not (Test-Path -LiteralPath $Registro)) { return }
    $m = Select-String -LiteralPath $Registro -Pattern 'MainEngineThread is returning (\d+)' | Select-Object -Last 1
    if ($m) { [int]$m.Matches[0].Groups[1].Value }
}

function Install-Oracle($Programa, [securestring]$Clave, [string[]]$Carpetas, [double]$Minutos = 90) {
    $n = $Programa.nombre
    $cfg = Get-Campo $Programa 'oracle' ([pscustomobject]@{ sid = 'FREE'; carpeta = 'C:\app\LabOracle\product\26ai' })
    $sid = $cfg.sid
    if (Test-OracleListo $sid) { return New-Resultado $n 'YaEstaba' 'la clave de SYSTEM no se cambio' }
    $otro = if ($sid -eq 'XE') { 'FREE', 'Oracle Free' } else { 'XE', 'Oracle XE' }
    if (Get-Service "OracleService$($otro[0])" -ErrorAction SilentlyContinue) { return New-Resultado $n 'Fallido' "esta PC ya tiene $($otro[1]) y no pueden convivir; desinstalalo primero o marca ese" }
    foreach ($var in 'ORACLE_HOME', 'TNS_ADMIN') { if (Get-VariableEquipo $var) { return New-Resultado $n 'Fallido' "el instalador de Oracle no admite la variable de entorno $var; borrala y vuelve a ejecutar" } }
    if (-not $Clave) { return New-Resultado $n 'Fallido' 'falta la clave de SYSTEM' }
    $zip = Find-InstaladorLocal $Programa $Carpetas
    if (-not $zip) { $zip = Find-InstaladorEscritorio $Programa }
    $url = Get-Campo $Programa 'url'
    if (-not $zip -and -not $url) { return New-Resultado $n 'Fallido' "falta el instalador: $($Programa.archivo -join ' o ')" }
    $tmp = Join-Path $env:TEMP ('ora-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    $bajado = "$tmp.zip"
    $fin = (Get-Date).AddMinutes($Minutos)
    try {
        # Sin ZIP en el USB ni en el Escritorio se descarga del sitio oficial y se comprueba antes de abrirlo.
        if (-not $zip) {
            if (-not (Save-Archivo $url $bajado $Minutos)) { return New-Resultado $n 'Fallido' 'no se pudo descargar' }
            if ((Get-FileHash -LiteralPath $bajado -Algorithm SHA256).Hash -ne $Programa.sha256) { return New-Resultado $n 'Fallido' 'la huella del archivo no coincide; no se instalo' }
            $zip = $bajado
        }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [IO.Compression.ZipFile]::ExtractToDirectory($zip, $tmp)
        $setup = Get-ChildItem $tmp -Recurse -Filter setup.exe | Select-Object -First 1
        $rsp = Get-ChildItem $tmp -Recurse -Filter "${sid}Install.rsp" | Select-Object -First 1
        if (-not $setup -or -not $rsp) { return New-Resultado $n 'Fallido' "el ZIP no corresponde a $n para Windows" }
        $valores = @{ INSTALLDIR = $cfg.carpeta; PASSWORD = (ConvertTo-Texto $Clave) }
        if ($sid -eq 'FREE') { $valores.MODIFY_DIRECTORY_PERMISSIONS = 'TRUE' }
        $lineas = Edit-Respuesta (Get-Content -LiteralPath $rsp.FullName) $valores
        [IO.File]::WriteAllLines($rsp.FullName, [string[]]$lineas)
        $log = Join-Path $setup.DirectoryName 'lab-setup.log'
        $r = Invoke-Proceso $setup.FullName "/s /v`"RSP_FILE=$($rsp.FullName)`" /v`"/L*v $log`" /v`"/qn`"" $Minutos
        if ($r.Vencido) { return New-Resultado $n 'Fallido' 'supero el tiempo limite' }
        if ($r.Codigo -notin 0, 3010) { return New-Resultado $n 'Fallido' "el instalador de Oracle se cerro con codigo $($r.Codigo)" $r.Codigo }
        # El instalador devuelve el control antes de terminar.
        $arranque = (Get-Date).AddMinutes(3)
        while ($null -eq ($codigo = Get-FinMsi $log)) {
            if ((Get-Date) -gt $fin) { return New-Resultado $n 'Fallido' 'supero el tiempo limite' }
            if ((Get-Date) -gt $arranque -and -not (Test-Path -LiteralPath $log)) { return New-Resultado $n 'Fallido' 'el instalador de Oracle no llego a empezar' $r.Codigo }
            Start-Sleep -Seconds 10
        }
        if ($codigo -notin 0, 3010 -or -not (Test-OracleListo $sid)) {
            return New-Resultado $n 'Fallido' 'Oracle no quedo iniciado; revisa C:\Program Files\Oracle\Inventory\logs' $codigo
        }
        New-Resultado $n 'Instalado' '' $codigo ($codigo -eq 3010)
    } catch { New-Resultado $n 'Fallido' "no se pudo instalar ($($_.Exception.GetBaseException().GetType().Name))" }
    finally { Remove-Item -LiteralPath $tmp, $bajado -Recurse -Force -ErrorAction SilentlyContinue }
}

# Carpeta principal de Oracle, tomada de su servicio.
function Get-HomeOracle([string]$Sid = 'FREE') {
    $s = Get-CimInstance Win32_Service -Filter "Name='OracleService$Sid'" -ErrorAction SilentlyContinue
    if ($s -and $s.PathName -match '^"?(.+?)\\bin\\oracle\.exe') { $Matches[1] }
}
function Get-RutaSqlplus([string]$Sid = 'FREE') { $h = Get-HomeOracle $Sid; if ($h) { Resolve-RutaLab "$h\bin\sqlplus.exe" } }

function Invoke-Sqlplus([string]$Conexion, [string[]]$Lineas, [string]$Sid = 'FREE') {
    $f = Join-Path $env:TEMP "lab-$([guid]::NewGuid().ToString('N')).sql"
    Set-Content -LiteralPath $f ($Lineas + 'exit') -Encoding ASCII
    try { (Invoke-Captura (Get-RutaSqlplus $Sid) "-L -S $Conexion `"@$f`"" -Entorno @{ ORACLE_SID = $Sid }).Texto } finally { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
}

# Anuncia la base al Listener y deja las bases internas abiertas tras cada reinicio.
function Register-Oracle([string]$Sid = 'FREE') {
    Invoke-Sqlplus '"/ as sysdba"' @('ALTER PLUGGABLE DATABASE ALL OPEN;', 'ALTER PLUGGABLE DATABASE ALL SAVE STATE;', 'ALTER SYSTEM REGISTER;') $Sid | Out-Null
}

# Entra por la red con un usuario inventado: si Oracle responde "clave incorrecta", el Listener y la base funcionan.
function Test-ListenerOracle([int]$Puerto = 1521, [string]$Sid = 'FREE') {
    foreach ($n in 1..6) {
        if ((Invoke-Sqlplus '/nolog' "connect lab_prueba/x@//localhost:$Puerto/$Sid" $Sid) -match 'ORA-01017') { return $true }
        Start-Sleep -Seconds 10
    }
    $false
}

function Get-DuenoPuerto([int]$Puerto) {
    $c = Get-NetTCPConnection -LocalPort $Puerto -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) { (Get-Process -Id $c.OwningProcess -ErrorAction SilentlyContinue).ProcessName }
}

# Causa habitual: el equipo cambio de nombre o de red y el Listener sigue buscando el anterior.
function Repair-ListenerOracle([string]$Raiz, [string]$Sid = 'FREE') {
    $n = 'Listener de Oracle'
    $s = Get-Service 'Oracle*TNSListener*' -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $s) { return New-Resultado $n 'Fallido' 'no existe el servicio del Listener' }
    if (-not $Raiz) { $h = Get-HomeOracle $Sid; if ($h) { $Raiz = Split-Path $h } }
    $archivos = @(if ($Raiz) { Get-ChildItem -LiteralPath $Raiz -Recurse -File -Include listener.ora, tnsnames.ora -ErrorAction SilentlyContinue | Where-Object { $_.Directory.Name -ne 'sample' } })
    $puerto = 1521
    foreach ($a in ($archivos | Where-Object Name -eq 'listener.ora')) { if ((Get-Content -LiteralPath $a.FullName -Raw) -match 'PORT\s*=\s*(\d+)') { $puerto = [int]$Matches[1] } }
    try {
        Set-Service $s.Name -StartupType Automatic
        Set-Service "OracleService$Sid" -StartupType Automatic
        if ($s.Status -ne 'Running') { Start-Service $s.Name -ErrorAction SilentlyContinue }
        Register-Oracle $Sid
        if (Test-ListenerOracle $puerto $Sid) { return New-Resultado $n 'Instalado' "responde en el puerto $puerto" }

        foreach ($a in $archivos) {
            $t = Get-Content -LiteralPath $a.FullName -Raw
            if (-not (Test-Path -LiteralPath "$($a.FullName).lab")) { Copy-Item -LiteralPath $a.FullName "$($a.FullName).lab" }
            [IO.File]::WriteAllText($a.FullName, [regex]::Replace($t, '(?i)(HOST\s*=\s*)[^)\s]+', '${1}localhost'))
        }
        Restart-Service $s.Name -Force -ErrorAction Stop
        Register-Oracle $Sid
        if (Test-ListenerOracle $puerto $Sid) { return New-Resultado $n 'Instalado' "reparado: ahora usa localhost, puerto $puerto" }
    } catch { }
    $dueno = Get-DuenoPuerto $puerto
    New-Resultado $n 'Fallido' ("no responde en el puerto $puerto" + $(if ($dueno) { "; lo tiene ocupado $dueno" } else { '; nadie escucha en el' }))
}

Export-ModuleMember -Function *
