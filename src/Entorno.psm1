Set-StrictMode -Version 2
Import-Module "$PSScriptRoot\Catalogo.psm1" -DisableNameChecking
Import-Module "$PSScriptRoot\Instalar.psm1" -DisableNameChecking

$script:ClaveEquipo = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment'

# Resuelve comodines a la version mas nueva. Devuelve $null si no existe.
function Resolve-RutaLab([string]$Ruta) {
    Get-Item -Path ([Environment]::ExpandEnvironmentVariables($Ruta)) -ErrorAction SilentlyContinue |
        Sort-Object { [regex]::Replace($_.FullName, '\d+', { param($m) $m.Value.PadLeft(10, '0') }) } -Descending |
        Select-Object -First 1 -ExpandProperty FullName
}

function Add-EntradaPath([string]$Actual, [string]$Nueva) {
    $norma = { param($x) [Environment]::ExpandEnvironmentVariables($x).TrimEnd('\') }
    $existentes = $Actual -split ';' | Where-Object { $_ } | ForEach-Object { & $norma $_ }
    if ($existentes -contains (& $norma $Nueva)) { return $Actual }
    (@($Actual.TrimEnd(';'), $Nueva) | Where-Object { $_ }) -join ';'
}

# Aplica PATH y variables de un programa. Devuelve avisos, si los hay.
function Set-EntornoPrograma($Programa, [string]$Clave = $script:ClaveEquipo, [string]$Respaldo = "$PSScriptRoot\..\registros") {
    $reg = Get-Item $Clave
    $actual = [string]$reg.GetValue('Path', '', 'DoNotExpandEnvironmentNames')
    $nuevo = $actual
    foreach ($ruta in (Get-Campo $Programa 'path' @())) {
        $real = Resolve-RutaLab $ruta
        if ($real) { $nuevo = Add-EntradaPath $nuevo $real } else { "$($Programa.nombre): la carpeta $ruta no existe; no se agrego al PATH" }
    }
    if ($nuevo -ne $actual) {
        New-Item -ItemType Directory -Force $Respaldo | Out-Null
        Set-Content -LiteralPath (Join-Path $Respaldo "path-$(Get-Date -Format yyyyMMdd-HHmmss-fff).txt") $actual -Encoding UTF8
        Set-ItemProperty $Clave Path $nuevo -Type ExpandString
    }
    $vars = Get-Campo $Programa 'variables'
    if ($vars) {
        foreach ($v in $vars.PSObject.Properties) {
            $real = Resolve-RutaLab $v.Value
            if ($real) { Set-ItemProperty $Clave $v.Name $real -Type String } else { "$($Programa.nombre): no existe $($v.Value); no se definio $($v.Name)" }
        }
    }
}

function New-Acceso($Acceso, [string]$Carpeta = "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Laboratorio") {
    $real = Resolve-RutaLab $Acceso.ruta
    if (-not $real) { return "$($Acceso.nombre): no existe $($Acceso.ruta); no se creo el acceso" }
    New-Item -ItemType Directory -Force $Carpeta | Out-Null
    $l = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path $Carpeta "$($Acceso.nombre).lnk"))
    $l.TargetPath = $real
    $l.Arguments = [string](Get-Campo $Acceso 'argumentos' '')
    $l.WorkingDirectory = Split-Path $real
    $l.Save()
}

# Quita a los alumnos el permiso de modificar una carpeta, salvo las que necesitan para trabajar.
function Protect-Carpeta($Proteccion) {
    $c = $Proteccion.carpeta
    if (-not (Test-Path -LiteralPath $c)) { return }
    $icacls = "$env:SystemRoot\System32\icacls.exe"
    $usar = { param($argumentos) $r = Invoke-Proceso $icacls $argumentos 15; if ($r.Vencido -or $r.Codigo -ne 0) { throw "no se pudieron ajustar los permisos de $c" } }
    & $usar "`"$c\*`" /reset /T /C /Q"
    & $usar "`"$c`" /inheritance:d /Q"
    & $usar "`"$c`" /remove:g *S-1-5-11 *S-1-5-32-545 *S-1-1-0 *S-1-5-4 /Q"
    & $usar "`"$c`" /grant *S-1-5-32-545:(OI)(CI)RX /Q"
    foreach ($e in $Proteccion.escribibles) {
        $ruta = Join-Path $c $e
        $archivo = [bool][IO.Path]::GetExtension($e)
        if (-not (Test-Path -LiteralPath $ruta)) { New-Item -Force -ItemType $(if ($archivo) { 'File' } else { 'Directory' }) $ruta | Out-Null }
        & $usar ("`"$ruta`" /grant *S-1-5-32-545:" + $(if ($archivo) { 'M' } else { '(OI)(CI)M' }) + ' /Q')
    }
}

# Relee PATH y variables del equipo en este proceso, para probar lo recien instalado.
function Update-EntornoSesion {
    $equipo = [Environment]::GetEnvironmentVariables('Machine')
    foreach ($k in $equipo.Keys) { if ($k -notin 'Path', 'PSModulePath', 'TEMP', 'TMP', 'USERNAME') { Set-Item "env:$k" $equipo[$k] } }
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
}

# Avisa a Windows para que las ventanas nuevas vean los cambios sin reiniciar.
function Send-CambioEntorno {
    if (-not ('Lab.Entorno' -as [type])) {
        Add-Type -Namespace Lab -Name Entorno -MemberDefinition '[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, UIntPtr w, string l, uint f, uint t, out UIntPtr r);'
    }
    $r = [UIntPtr]::Zero
    [void][Lab.Entorno]::SendMessageTimeout([IntPtr]0xffff, 0x1A, [UIntPtr]::Zero, 'Environment', 2, 5000, [ref]$r)
}

Export-ModuleMember -Function *
