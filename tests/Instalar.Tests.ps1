BeforeAll {
    Import-Module "$PSScriptRoot\..\src\Catalogo.psm1" -Force -Global
    Import-Module "$PSScriptRoot\..\src\Instalar.psm1" -Force
    function W($extra = @{}) { [pscustomobject](@{ nombre = 'P'; origen = 'winget'; id = 'A.B' } + $extra) }
}
Describe 'winget' {
    BeforeEach {
        $script:codigo = 0; $script:vencido = $false
        Mock Get-RutaWinget -ModuleName Instalar { 'winget.exe' }
        Mock Invoke-Proceso -ModuleName Instalar { [pscustomobject]@{ Codigo = $codigo; Vencido = $vencido } }
    }
    It 'codigo <c> es <e>' -TestCases @(
        @{ c = 0; e = 'Instalado' }, @{ c = 3010; e = 'Instalado' }, @{ c = 1641; e = 'Instalado' }, @{ c = -1978334967; e = 'Instalado' }
        @{ c = -1978335189; e = 'YaEstaba' }, @{ c = -1978335135; e = 'YaEstaba' }, @{ c = -1978335212; e = 'Fallido' }, @{ c = 1603; e = 'Fallido' }
    ) { $script:codigo = $c; (Install-Programa (W)).Estado | Should -Be $e }
    It '3010 pide reinicio' { $script:codigo = 3010; (Install-Programa (W)).Reiniciar | Should -BeTrue }
    It '0 no pide reinicio' { (Install-Programa (W)).Reiniciar | Should -BeFalse }
    It 'vencido es fallido y lo explica' {
        $script:vencido = $true; $r = Install-Programa (W)
        $r.Estado | Should -Be 'Fallido'; $r.Detalle | Should -Match 'tiempo'
    }
    It 'pide instalacion para todo el equipo, sin preguntas' {
        Install-Programa (W)
        Should -Invoke Invoke-Proceso -ModuleName Instalar -Times 1 -ParameterFilter {
            $Argumentos -match '--id "A.B" -e' -and $Argumentos -match '--scope machine' -and $Argumentos -match '--disable-interactivity' -and $Argumentos -match '--accept-package-agreements' -and $Argumentos -match '--no-upgrade'
        }
    }
    It 'alcance auto no fuerza --scope' {
        Install-Programa (W @{ alcance = 'auto' })
        Should -Invoke Invoke-Proceso -ModuleName Instalar -Times 1 -ParameterFilter { $Argumentos -notmatch '--scope' }
    }
    It 'alcance user se deja para Lab Sistemas' {
        $r = Install-Programa (W @{ alcance = 'user' })
        $r.Estado | Should -Be 'Omitido'; $r.Detalle | Should -Match 'Lab Sistemas'
        Should -Invoke Invoke-Proceso -ModuleName Instalar -Times 0
    }
    It 'pasa las cargas de Visual Studio' {
        Install-Programa (W @{ cargas = @('X.Uno', 'X.Dos') })
        Should -Invoke Invoke-Proceso -ModuleName Instalar -Times 1 -ParameterFilter {
            $Argumentos -match '--override "--quiet --wait --norestart --includeRecommended --add X.Uno --add X.Dos"'
        }
    }
    It 'respeta los minutos del programa' {
        Install-Programa (W @{ minutos = 99 })
        Should -Invoke Invoke-Proceso -ModuleName Instalar -Times 1 -ParameterFilter { $Minutos -eq 99 }
    }
    It 'una excepcion se convierte en fallido' {
        Mock Invoke-Proceso -ModuleName Instalar { throw 'roto' }
        (Install-Programa (W)).Detalle | Should -Match 'roto'
    }
    It 'un manual se omite' { (Install-Programa ([pscustomobject]@{ nombre = 'M'; origen = 'local'; manual = $true })).Estado | Should -Be 'Omitido' }
}
Describe 'local' {
    BeforeEach {
        Remove-Item "$TestDrive\*" -Recurse -Force; New-Item -ItemType Directory "$TestDrive\usb" | Out-Null
        $p = [pscustomobject]@{ nombre = 'L'; origen = 'local'; archivo = 'l*.exe'; argumentos = '/S'; detectar = @("$TestDrive\app*\l.exe") }
    }
    It 'sin instalador falla y dice que archivo falta' { (Install-Programa $p "$TestDrive\usb").Detalle | Should -Match 'l\*\.exe' }
    It 'no reinstala lo detectado' {
        Mock Invoke-Proceso -ModuleName Instalar { }
        New-Item -Force "$TestDrive\app 1\l.exe" | Out-Null
        (Install-Programa $p "$TestDrive\usb").Estado | Should -Be 'YaEstaba'
        Should -Invoke Invoke-Proceso -ModuleName Instalar -Times 0
    }
    It 'codigo 0 sin programa instalado es fallido' {
        Mock Invoke-Proceso -ModuleName Instalar { [pscustomobject]@{ Codigo = 0; Vencido = $false } }
        Set-Content "$TestDrive\usb\l1.exe" x
        (Install-Programa $p "$TestDrive\usb").Estado | Should -Be 'Fallido'
    }
}
Describe 'zip' {
    BeforeEach {
        Remove-Item "$TestDrive\*" -Recurse -Force
        New-Item -ItemType Directory "$TestDrive\usb", "$TestDrive\x\raiz-1\bin" | Out-Null
        Set-Content "$TestDrive\x\raiz-1\bin\a.txt" hola
        Compress-Archive "$TestDrive\x\raiz-1" "$TestDrive\usb\a.zip"
        $h = (Get-FileHash "$TestDrive\usb\a.zip").Hash
        $p = [pscustomobject]@{ nombre = 'Z'; origen = 'zip'; url = 'https://ejemplo.invalid/a.zip'; sha256 = $h; destino = "$TestDrive\Con Espacio\z" }
    }
    It 'usa la copia del USB y quita la carpeta raiz' {
        (Install-Programa $p "$TestDrive\usb").Estado | Should -Be 'Instalado'
        Get-Content "$TestDrive\Con Espacio\z\bin\a.txt" | Should -Be 'hola'
    }
    It 'la segunda vez ya estaba' { Install-Programa $p "$TestDrive\usb"; (Install-Programa $p "$TestDrive\usb").Estado | Should -Be 'YaEstaba' }
    It 'con huella distinta no extrae nada' {
        $p.sha256 = 'b' * 64; $r = Install-Programa $p "$TestDrive\usb"
        $r.Estado | Should -Be 'Fallido'; $r.Detalle | Should -Match 'huella'; $p.destino | Should -Not -Exist
    }
    It 'un jar se copia y recibe su lanzador' {
        Set-Content "$TestDrive\usb\t.jar" jar
        $j = [pscustomobject]@{ nombre = 'J'; origen = 'zip'; url = 'https://ejemplo.invalid/t.jar'; sha256 = (Get-FileHash "$TestDrive\usb\t.jar").Hash
            destino = "$TestDrive\j"; archivoFinal = 'final.jar'; lanzador = [pscustomobject]@{ nombre = 'j.bat'; texto = '@java %*' } }
        (Install-Programa $j "$TestDrive\usb").Estado | Should -Be 'Instalado'
        "$TestDrive\j\final.jar" | Should -Exist; Get-Content "$TestDrive\j\j.bat" | Should -Be '@java %*'
    }
}
Describe 'Invoke-Proceso real' {
    It 'devuelve el codigo de salida' { (Invoke-Proceso "$env:SystemRoot\System32\cmd.exe" '/c exit 7' 1).Codigo | Should -Be 7 }
    It 'al vencer cierra tambien los procesos hijos' {
        $marca = Get-Random -Minimum 3000 -Maximum 9000
        $r = Invoke-Proceso "$env:SystemRoot\System32\cmd.exe" "/c ping -n $marca 127.0.0.1 >nul" 0.03
        $r.Vencido | Should -BeTrue
        Start-Sleep -Milliseconds 500
        Get-CimInstance Win32_Process -Filter "Name='PING.EXE'" | Where-Object CommandLine -match $marca | Should -BeNullOrEmpty
    }
}
Describe 'Dependencias innecesarias' {
    It 'omite las dependencias solo cuando el catalogo lo pide' {
        Get-ArgumentosWinget ([pscustomobject]@{ id = 'A.B'; sinDependencias = $true }) 'machine' | Should -Match '--skip-dependencies'
        Get-ArgumentosWinget ([pscustomobject]@{ id = 'A.B' }) 'machine' | Should -Not -Match '--skip-dependencies'
    }
    It 'NetBeans usa el JDK 21 del laboratorio y no instala otro' {
        $nb = (Get-Content "$PSScriptRoot\..\config\programas.json" -Raw -Encoding UTF8 | ConvertFrom-Json).categorias.programas | Where-Object nombre -like 'NetBeans*'
        $nb.sinDependencias | Should -BeTrue; $nb.requiere | Should -Be 'JDK 21 (Temurin)'
    }
}
Describe 'Programa local con descarga' {
    BeforeEach {
        $p = [pscustomobject]@{ nombre = 'P'; archivo = @('p*.exe'); argumentos = '/S'; detectar = @("$TestDrive\listo.txt"); url = 'https://x.org/p-1.exe'; sha256 = ('0' * 64) }
        Remove-Item "$TestDrive\listo.txt" -ErrorAction SilentlyContinue
        Mock Find-InstaladorEscritorio -ModuleName Instalar { }
        Mock Save-Archivo -ModuleName Instalar { $script:d = $Destino; Set-Content $Destino 'bueno'; $true }
        Mock Invoke-Proceso -ModuleName Instalar { Set-Content "$TestDrive\listo.txt" x; [pscustomobject]@{ Codigo = 0; Vencido = $false } }
    }
    It 'lo descarga, lo instala y borra la descarga' {
        Set-Content "$TestDrive\m" 'bueno'; $p.sha256 = (Get-FileHash "$TestDrive\m").Hash
        (Install-Local $p @() 1).Estado | Should -Be 'Instalado'; Split-Path $script:d -Leaf | Should -BeLike '*.exe'; Test-Path $script:d | Should -BeFalse
    }
    It 'si la huella no coincide no lo ejecuta' {
        (Install-Local $p @() 1).Detalle | Should -Match 'huella'; Should -Invoke Invoke-Proceso -ModuleName Instalar -Times 0
    }
}
Describe 'Save-Archivo' {
    It 'no se hace pasar por un navegador, porque SourceForge lo rechaza' {
        (Get-Command Save-Archivo).Definition | Should -Not -Match 'Mozilla'
    }
}
