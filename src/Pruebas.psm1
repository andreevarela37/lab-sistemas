Set-StrictMode -Version 2
Import-Module "$PSScriptRoot\Catalogo.psm1" -DisableNameChecking
Import-Module "$PSScriptRoot\Instalar.psm1" -DisableNameChecking
Import-Module "$PSScriptRoot\Entorno.psm1" -DisableNameChecking
Import-Module "$PSScriptRoot\BasesDatos.psm1" -DisableNameChecking

function New-Prueba([string]$Nombre, [bool]$Bien, [string]$Detalle = '') {
    if ($Detalle.Length -gt 300) { $Detalle = $Detalle.Substring($Detalle.Length - 300) }
    New-Resultado "Prueba: $Nombre" $(if ($Bien) { 'Funciona' } else { 'No funciona' }) $(if ($Bien) { '' } else { $Detalle })
}

function Test-Ejemplo([string]$Nombre, [string]$Ruta, [string]$Argumentos, [string]$Carpeta = $env:TEMP, [double]$Minutos = 2, [hashtable]$Entorno = @{}) {
    if (-not $Ruta) { return New-Prueba $Nombre $false 'no se encontro el programa' }
    try {
        $r = Invoke-Captura $Ruta $Argumentos $Carpeta $Minutos $Entorno
        New-Prueba $Nombre ($r.Texto -match 'LAB OK') $r.Texto
    } catch { New-Prueba $Nombre $false $_.Exception.Message }
}

# Compila y, si compilo, ejecuta.
function Test-Compilado($Nombre, $Compilador, $Argumentos, $Ejecutar, $ArgumentosEjecutar, $Carpeta) {
    if (-not $Compilador) { return New-Prueba $Nombre $false 'no se encontro el compilador' }
    try { $r = Invoke-Captura $Compilador $Argumentos $Carpeta } catch { return New-Prueba $Nombre $false $_.Exception.Message }
    if ($r.Codigo -ne 0) { return New-Prueba $Nombre $false "no compilo: $($r.Texto)" }
    Test-Ejemplo $Nombre $Ejecutar $ArgumentosEjecutar $Carpeta
}

function Test-CSharp([string]$Carpeta) {
    $dotnet = Resolve-RutaLab "$env:ProgramFiles\dotnet\dotnet.exe"
    if (-not $dotnet) { return New-Prueba 'C#' $false 'no se encontro dotnet' }
    $env1 = @{ DOTNET_CLI_TELEMETRY_OPTOUT = '1'; DOTNET_NOLOGO = '1' }
    $d = Join-Path $Carpeta 'cs'
    $r = Invoke-Captura $dotnet "new console -o `"$d`"" $Carpeta 5 $env1
    if ($r.Codigo -ne 0) { return New-Prueba 'C#' $false $r.Texto }
    Copy-Item -LiteralPath "$Carpeta\hola.cs" "$d\Program.cs" -Force
    Test-Ejemplo 'C#' $dotnet 'run' $d 5 $env1
}

function Test-Astro([string]$Carpeta) {
    $npm = Resolve-RutaLab "$env:ProgramFiles\nodejs\npm.cmd"
    if (-not $npm) { return New-Prueba 'Astro' $false 'no se encontro npm' }
    $cmd = "$env:SystemRoot\System32\cmd.exe"; $e = @{ ASTRO_TELEMETRY_DISABLED = '1'; CI = '1' }
    $r = Invoke-Captura $cmd "/d /s /c `"`"$npm`" create --yes astro@latest sitio -- --template minimal --install --no-git --yes`"" $Carpeta 10 $e
    if (-not (Test-Path "$Carpeta\sitio\package.json")) { return New-Prueba 'Astro' $false $r.Texto }
    $r = Invoke-Captura $cmd "/d /s /c `"`"$npm`" run build`"" "$Carpeta\sitio" 5 $e
    New-Prueba 'Astro' (Test-Path "$Carpeta\sitio\dist\index.html") $r.Texto
}

# El MySQL de XAMPP no queda como servicio: se enciende, se consulta y se apaga.
function Test-MySqlXampp {
    $b = 'C:\xampp\mysql\bin'
    if (-not (Test-Path "$b\mysqld.exe")) { return New-Prueba 'MySQL (XAMPP)' $false 'no se encontro MySQL' }
    $propio = -not (Get-Process mysqld -ErrorAction SilentlyContinue)
    try {
        if ($propio) { Start-Process "$b\mysqld.exe" "--defaults-file=$b\my.ini --standalone" -WindowStyle Hidden }
        foreach ($i in 1..15) {
            $r = Test-Ejemplo 'MySQL (XAMPP)' "$b\mysql.exe" '-u root -N -e "select ''LAB OK''"'
            if ($r.Estado -eq 'Funciona') { break }
            Start-Sleep -Seconds 2
        }
        $r
    } finally { if ($propio) { Invoke-Captura "$b\mysqladmin.exe" '-u root shutdown' | Out-Null } }
}

# Comando "comprobar" del catalogo: basta con que termine sin error.
function Test-Comando($Programa) {
    $r = Invoke-Captura "$env:SystemRoot\System32\cmd.exe" "/d /s /c `"$($Programa.comprobar)`""
    New-Prueba $Programa.nombre ($r.Codigo -eq 0) $r.Texto
}

function Get-PruebasDe($Seleccion, [hashtable]$Claves, [string]$T) {
    $n = @($Seleccion.nombre)
    if ('Code::Blocks + MinGW' -in $n) {
        $b = 'C:\Program Files\CodeBlocks\MinGW\bin'
        { Test-Compilado 'C' (Resolve-RutaLab "$b\gcc.exe") 'hola.c -o c.exe' "$T\c.exe" '' $T }.GetNewClosure()
        { Test-Compilado 'C++' (Resolve-RutaLab "$b\g++.exe") 'hola.cpp -static -o cpp.exe' "$T\cpp.exe" '' $T }.GetNewClosure()
    }
    if ('JDK 21 (Temurin)' -in $n) {
        $j = Resolve-RutaLab "$env:ProgramFiles\Eclipse Adoptium\jdk-21*"
        { Test-Compilado 'Java' $(if ($j) { "$j\bin\javac.exe" }) 'Hola.java' "$j\bin\java.exe" 'Hola' $T }.GetNewClosure()
    }
    if ($n -match '^\.NET SDK') { { Test-CSharp $T }.GetNewClosure() }
    if ('Python 3.13' -in $n) { { Test-Ejemplo 'Python' (Resolve-RutaLab "$env:ProgramFiles\Python313\python.exe") 'hola.py' $T }.GetNewClosure() }
    if ('Anaconda' -in $n) { { Test-Ejemplo 'Anaconda' (Resolve-RutaLab "$env:ProgramData\anaconda3\python.exe") 'hola.py' $T }.GetNewClosure() }
    if ('Node.js LTS' -in $n) {
        { Test-Ejemplo 'JavaScript' (Resolve-RutaLab "$env:ProgramFiles\nodejs\node.exe") 'hola.js' $T }.GetNewClosure()
        { Test-Astro $T }.GetNewClosure()
    }
    if ('XAMPP' -in $n) {
        { Test-Ejemplo 'PHP' (Resolve-RutaLab 'C:\xampp\php\php.exe') 'hola.php' $T }.GetNewClosure()
        { Test-MySqlXampp }
    }
    if ('SQL Server 2022 Express' -in $n) { { $i = Get-InstanciaSql; New-Prueba 'SQL Server' ($i -and (Invoke-Sql $i.Servidor "SELECT 'LAB OK'") -eq 'LAB OK') 'no respondio' } }
    if ('MongoDB Server' -in $n -and 'MongoDB Shell' -in $n) {
        { $m = Get-Command mongosh.exe -ErrorAction SilentlyContinue; Test-Ejemplo 'MongoDB' $(if ($m) { $m.Source }) '--quiet --eval "db.runCommand({ping:1}).ok===1 && print(''LAB OK'')"' }
    }
    if ('PostgreSQL 17' -in $n) {
        $c = if ($Claves['postgres']) { ConvertTo-Texto $Claves['postgres'] } else { 'postgres' }
        { Test-Ejemplo 'PostgreSQL' (Get-RutaPsql) '-w -h localhost -U postgres -t -c "select ''LAB OK''"' -Entorno @{ PGPASSWORD = $c } }.GetNewClosure()
    }
    foreach ($o in @($Seleccion | Where-Object { Get-Campo $_ 'oracle' })) {
        $sid = $o.oracle.sid
        Set-Content "$T\ora.sql" "select 'LAB OK' from dual;", 'exit' -Encoding ASCII
        { Test-Ejemplo 'Oracle' (Get-RutaSqlplus $sid) '-L -S "/ as sysdba" @ora.sql' $T -Entorno @{ ORACLE_SID = $sid } }.GetNewClosure()
    }
    foreach ($p in $Seleccion) { if (Get-Campo $p 'comprobar') { { Test-Comando $p }.GetNewClosure() } }
}

# Prueba solo lo que se eligio. Trabaja en una carpeta temporal que borra al final.
function Test-Lenguajes($Seleccion, [hashtable]$Claves = @{}) {
    $t = Join-Path $env:TEMP ('prueba-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory $t | Out-Null
    try {
        Copy-Item "$PSScriptRoot\..\pruebas\*" $t
        foreach ($prueba in @(Get-PruebasDe $Seleccion $Claves $t)) {
            try { & $prueba } catch { New-Prueba 'ejemplo' $false $_.Exception.GetBaseException().Message }
        }
    } finally { Remove-Item -LiteralPath $t -Recurse -Force -ErrorAction SilentlyContinue }
}

Export-ModuleMember -Function *
