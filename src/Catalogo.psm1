Set-StrictMode -Version 2

function Get-Campo($Objeto, [string]$Nombre, $Defecto = $null) {
    $p = $Objeto.PSObject.Properties[$Nombre]
    if ($p -and $null -ne $p.Value) { $p.Value } else { $Defecto }
}

function Get-Catalogo([string]$Ruta) {
    $cat = Get-Content -LiteralPath $Ruta -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($c in $cat.categorias) {
        foreach ($p in $c.programas) { $p | Add-Member categoria $c.nombre -Force }
    }
    $cat
}

function Get-TodosLosProgramas($Catalogo) { foreach ($c in $Catalogo.categorias) { $c.programas } }

# Devuelve la lista de errores; vacia si el catalogo es valido.
function Test-Catalogo($Catalogo) {
    $todos = @(Get-TodosLosProgramas $Catalogo)
    $todos | Group-Object nombre | Where-Object Count -gt 1 | ForEach-Object { "$($_.Name): nombre repetido" }
    foreach ($p in $todos) {
        $n = $p.nombre
        $manual = Get-Campo $p 'manual' $false
        if ($manual -and (Get-Campo $p 'base' $false)) { "${n}: un programa manual no puede ser base" }
        switch (Get-Campo $p 'origen') {
            'winget' {
                if (-not (Get-Campo $p 'id')) { "${n}: winget sin id" }
                if ((Get-Campo $p 'alcance' 'machine') -notin 'machine', 'auto', 'user') { "${n}: alcance no valido" }
            }
            'zip' {
                if ($manual) { break }
                if ("$(Get-Campo $p 'url')" -notmatch '^https://') { "${n}: zip necesita una url https" }
                if ("$(Get-Campo $p 'sha256')" -notmatch '^[0-9a-fA-F]{64}$') { "${n}: zip sin sha256 valido" }
                if ("$(Get-Campo $p 'destino')" -notmatch '^[A-Za-z]:\\[^\\]+\\[^\\]+') { "${n}: zip sin destino valido (minimo C:\carpeta\programa)" }
            }
            'local' {
                if ($manual) { break }
                if (-not (Get-Campo $p 'archivo')) { "${n}: local sin archivo" }
                if (-not (Get-Campo $p 'detectar')) { "${n}: local sin detectar" }
                if ((Get-Campo $p 'url') -and ($p.url -notmatch '^https://' -or "$(Get-Campo $p 'sha256')" -notmatch '^[0-9a-fA-F]{64}$')) { "${n}: url sin https o sin sha256 valido" }
            }
            default { "${n}: origen no valido" }
        }
    }
    foreach ($m in $Catalogo.materias.PSObject.Properties) {
        foreach ($n in $m.Value) { if ($n -notin $todos.nombre) { "$($m.Name): '$n' no existe en el catalogo" } }
    }
}

function Get-Seleccion($Catalogo, [string[]]$Nombres) {
    @(Get-TodosLosProgramas $Catalogo | Where-Object { $_.nombre -in $Nombres })
}

function Get-ProgramasDeMateria($Catalogo, [string]$Materia) { @($Catalogo.materias.$Materia) }

function Find-InstaladorLocal($Programa, [string[]]$Carpetas) {
    foreach ($carpeta in $Carpetas) {
        if (-not $carpeta -or -not (Test-Path -LiteralPath $carpeta -ErrorAction SilentlyContinue)) { continue }
        $hallado = foreach ($patron in $Programa.archivo) { Get-ChildItem -LiteralPath $carpeta -Filter $patron -File -ErrorAction SilentlyContinue }
        if ($hallado) { return ($hallado | Sort-Object LastWriteTime -Descending | Select-Object -First 1).FullName }
    }
}

# El archivo es autentico si su huella es la oficial o, sin huella, si lo firmo el fabricante.
function Test-Autentico([string]$Ruta, $Programa) {
    $huella = Get-Campo $Programa 'sha256'
    if ($huella) { return (Get-FileHash -LiteralPath $Ruta -Algorithm SHA256 -ErrorAction SilentlyContinue).Hash -eq $huella }
    $firmante = Get-Campo $Programa 'firmante'
    if (-not $firmante) { return $false }
    $f = Get-AuthenticodeSignature -LiteralPath $Ruta
    "$($f.Status)" -eq 'Valid' -and $f.SignerCertificate.Subject -match "(^|, )O=""?($firmante)"
}

# Escritorio (suelto o en LabInstaladores) y Descargas de cualquier cuenta. Ahi cualquiera puede
# dejar un archivo, por eso solo se acepta si es autentico.
function Find-InstaladorEscritorio($Programa, [string]$Usuarios = "$env:SystemDrive\Users") {
    foreach ($sitio in 'Desktop\LabInstaladores', 'OneDrive*\Desktop\LabInstaladores', 'OneDrive*\Escritorio\LabInstaladores', 'Desktop', 'OneDrive*\Desktop', 'OneDrive*\Escritorio', 'Downloads') {
        foreach ($patron in $Programa.archivo) {
            foreach ($f in (Get-ChildItem "$Usuarios\*\$sitio\$patron" -File -ErrorAction SilentlyContinue)) {
                if (Test-Autentico $f.FullName $Programa) { return $f.FullName }
            }
        }
    }
}

# Solo USB: en un disco interno un alumno podria dejar un archivo que luego se ejecutaria como administrador.
function Test-UnidadExterna([IO.DriveInfo]$Unidad) {
    if ($Unidad.Name.TrimEnd('\') -eq $env:SystemDrive) { return $false }
    if ($Unidad.DriveType -eq 'Removable') { return $true }
    if ($Unidad.DriveType -ne 'Fixed') { return $false }
    try { (Get-Partition -DriveLetter $Unidad.Name[0] -ErrorAction Stop | Get-Disk -ErrorAction Stop).BusType -eq 'USB' } catch { $false }
}

# Carpetas configuradas mas X:\LabInstaladores en cada unidad USB.
function Get-CarpetasInstaladores($Ajustes) {
    @($Ajustes.carpetasInstaladores) + @([IO.DriveInfo]::GetDrives() | Where-Object { $_.IsReady -and (Test-UnidadExterna $_) } |
        ForEach-Object { Join-Path $_.Name $Ajustes.carpetaEnUnidades })
}

Export-ModuleMember -Function *
