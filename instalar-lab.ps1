# Laboratorio de Sistemas. Uso:
#   irm "https://raw.githubusercontent.com/andreevarela37/lab-sistemas/main/instalar-lab.ps1" | iex
# Tambien funciona sin Internet para el propio script: ejecutalo desde una copia en USB.
# Este archivo debe ser ASCII y sin BOM para que funcione con iex.
& {
    param($Aqui)
    $ErrorActionPreference = 'Stop'
    $repo = 'andreevarela37/lab-sistemas'
    $version = 'v1.0.0'
    $destino = "$env:ProgramFiles\LabSistemas"
    $ps = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

    $yo = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not $yo.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Write-Host 'Windows pedira la clave de Administrador...'
        $arg = if ($Aqui) { "-NoProfile -ExecutionPolicy Bypass -File `"$Aqui\instalar-lab.ps1`"" }
               else { "-NoProfile -ExecutionPolicy Bypass -Command `"irm 'https://raw.githubusercontent.com/$repo/main/instalar-lab.ps1' | iex`"" }
        Start-Process $ps $arg -Verb RunAs
        return
    }

    $tmp = $null
    try {
        if ($Aqui -and (Test-Path "$Aqui\src\Iniciar.ps1")) { $origen = $Aqui }
        else {
            Write-Host "Descargando la version $version..."
            $tmp = Join-Path $env:TEMP ('lab-' + [guid]::NewGuid().ToString('N'))
            New-Item -ItemType Directory $tmp | Out-Null
            (New-Object Net.WebClient).DownloadFile("https://github.com/$repo/archive/refs/tags/$version.zip", "$tmp\lab.zip")
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            [IO.Compression.ZipFile]::ExtractToDirectory("$tmp\lab.zip", "$tmp\x")
            $origen = (Get-ChildItem "$tmp\x" -Directory | Select-Object -First 1).FullName
        }
        New-Item -ItemType Directory -Force $destino | Out-Null
        foreach ($c in 'src', 'config', 'pruebas') {
            & "$env:SystemRoot\System32\robocopy.exe" "$origen\$c" "$destino\$c" /MIR /NFL /NDL /NJH /NJS /NP | Out-Null
            if ($LASTEXITCODE -ge 8) { throw "No se pudo copiar $c a $destino" }
        }
    } finally { if ($tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue } }
    Start-Process $ps "-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$destino\src\Iniciar.ps1`""
} $PSScriptRoot
