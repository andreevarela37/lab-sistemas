BeforeAll {
    Import-Module "$PSScriptRoot\..\src\Catalogo.psm1" -Force
    $real = "$PSScriptRoot\..\config\programas.json"
    function Nuevo($programas, $materias = @{}) {
        [pscustomobject]@{
            categorias = @([pscustomobject]@{ nombre = 'X'; programas = @($programas | ForEach-Object { [pscustomobject]$_ }) })
            materias = [pscustomobject]$materias
            extensionesVSCode = @()
        }
    }
    $huella = 'a' * 64
}
Describe 'Test-Catalogo' {
    It 'el catalogo real es valido' { Test-Catalogo (Get-Catalogo $real) | Should -BeNullOrEmpty }
    It 'rechaza winget sin id' { Test-Catalogo (Nuevo @{ nombre = 'A'; origen = 'winget' }) | Should -Match 'sin id' }
    It 'rechaza nombres repetidos' {
        Test-Catalogo (Nuevo @{ nombre = 'A'; origen = 'winget'; id = 'a' }, @{ nombre = 'A'; origen = 'winget'; id = 'b' }) | Should -Match 'repetido'
    }
    It 'rechaza materia con programa inexistente' {
        Test-Catalogo (Nuevo @{ nombre = 'A'; origen = 'winget'; id = 'a' } @{ M = @('Z') }) | Should -Match 'no existe'
    }
    It 'rechaza un origen desconocido' { Test-Catalogo (Nuevo @{ nombre = 'A'; origen = 'web' }) | Should -Match 'origen' }
    It 'rechaza zip sin url https' { Test-Catalogo (Nuevo @{ nombre = 'A'; origen = 'zip'; sha256 = $huella; destino = 'C:\A\B'; url = 'http://x' }) | Should -Match 'url' }
    It 'rechaza zip sin huella' { Test-Catalogo (Nuevo @{ nombre = 'A'; origen = 'zip'; url = 'https://x'; destino = 'C:\A\B' }) | Should -Match 'sha256' }
    It 'rechaza local sin archivo' { Test-Catalogo (Nuevo @{ nombre = 'A'; origen = 'local'; detectar = 'C:\A' }) | Should -Match 'archivo' }
    It 'rechaza local sin detectar' { Test-Catalogo (Nuevo @{ nombre = 'A'; origen = 'local'; archivo = 'a.exe' }) | Should -Match 'detectar' }
    It 'acepta un programa manual sin archivo' { Test-Catalogo (Nuevo @{ nombre = 'A'; origen = 'local'; manual = $true }) | Should -BeNullOrEmpty }
    It 'rechaza un manual en la seleccion base' { Test-Catalogo (Nuevo @{ nombre = 'A'; origen = 'local'; manual = $true; base = $true }) | Should -Match 'manual' }
}
Describe 'Seleccion' {
    BeforeAll { $cat = Get-Catalogo $real }
    It 'conserva el orden del catalogo' { (Get-Seleccion $cat 'Git', 'JDK 21 (Temurin)').nombre[0] | Should -Be 'JDK 21 (Temurin)' }
    It 'cada programa sabe su categoria' { (Get-Seleccion $cat 'Git').categoria | Should -Be 'Editores y control de versiones' }
    It 'devuelve los programas de una materia' { Get-ProgramasDeMateria $cat 'ISC-312 Teoria de la Computacion' | Should -Contain 'JFLAP' }
    It 'lee bien los acentos' { $cat.materias.PSObject.Properties.Name -match 'ISC-336' | Should -Be ('ISC-336 Dise' + [char]0xF1 + 'o Digital') }
}
Describe 'Find-InstaladorLocal' {
    BeforeAll {
        New-Item -ItemType Directory "$TestDrive\i" | Out-Null
        Set-Content "$TestDrive\i\prog-1.exe" a; (Get-Item "$TestDrive\i\prog-1.exe").LastWriteTime = '2020-01-01'
        Set-Content "$TestDrive\i\prog-2.exe" b
        $p = [pscustomobject]@{ nombre = 'P'; archivo = 'prog-*.exe' }
    }
    It 'devuelve el mas reciente' { Find-InstaladorLocal $p "$TestDrive\i" | Should -Be "$TestDrive\i\prog-2.exe" }
    It 'tolera carpetas que no existen' { Find-InstaladorLocal $p 'Q:\nada', "$TestDrive\i" | Should -Be "$TestDrive\i\prog-2.exe" }
    It 'devuelve nulo si no hay' { Find-InstaladorLocal ([pscustomobject]@{ nombre = 'P'; archivo = 'zzz*.exe' }) "$TestDrive\i" | Should -BeNullOrEmpty }
}
