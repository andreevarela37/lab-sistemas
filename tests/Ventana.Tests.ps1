BeforeAll {
    Import-Module "$PSScriptRoot\..\src\Catalogo.psm1" -Force
    Import-Module "$PSScriptRoot\..\src\Ventana.psm1" -Force
    $cat = Get-Catalogo "$PSScriptRoot\..\config\programas.json"
    $todos = @(Get-TodosLosProgramas $cat)
    $clave = ConvertTo-SecureString 'x' -AsPlainText -Force
}
Describe 'Ventana' {
    BeforeEach { $v = New-Ventana $cat @{} }
    It 'abre con la seleccion base exacta' {
        (Get-Marcados $v | Sort-Object) | Should -Be (($todos | Where-Object base).nombre | Sort-Object)
    }
    It 'Todos marca todo menos manuales y alternativas' {
        Set-Marcados $v (Get-NombresElegibles $v)
        (Get-Marcados $v).Count | Should -Be @($todos | Where-Object { -not (Get-Campo $_ 'manual' $false) -and -not (Get-Campo $_ 'alternativa' $false) }).Count
    }
    It 'el boton de archivos de alumnos abre la lista en otro proceso' {
        Mock Start-Process -ModuleName Ventana { }
        $v.uiArchivos.RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
        Should -Invoke Start-Process -ModuleName Ventana -Times 1 -Exactly -ParameterFilter { "$ArgumentList" -match '-STA .*src\\VerLimpieza\.ps1"$' }
        Test-Path "$PSScriptRoot\..\src\VerLimpieza.ps1" | Should -BeTrue
    }
    It 'Limpiar no deja nada' { Set-Marcados $v @(); @(Get-Marcados $v).Count | Should -Be 0 }
    It 'una materia agrega sus programas sin quitar los demas' {
        Set-Marcados $v @('Git'); Add-Materia $v $cat 'ISC-312 Teoria de la Computacion'
        (Get-Marcados $v | Sort-Object) | Should -Be @('Git', 'JDK 21 (Temurin)', 'JFLAP')
    }
    It 'la casilla de categoria refleja todo, nada o parte' {
        $c = $v.Categorias['Java']
        Set-Marcados $v @('Maven'); $c.IsChecked | Should -BeNullOrEmpty
        Set-Marcados $v @(); $c.IsChecked | Should -BeFalse
        Set-Marcados $v ($cat.categorias[0].programas.nombre); $c.IsChecked | Should -BeTrue
    }
    It 'un manual no se puede marcar' { Set-Marcados $v @('AutoCAD'); @(Get-Marcados $v).Count | Should -Be 0; $v.Casillas['AutoCAD'].IsEnabled | Should -BeFalse }
    It 'buscar oculta lo que no coincide pero no lo desmarca' {
        Set-Marcados $v @('Git', 'JFLAP'); Set-Filtro $v 'jfl'
        "$($v.Casillas['Git'].Visibility)" | Should -Be 'Collapsed'; "$($v.Casillas['JFLAP'].Visibility)" | Should -Be 'Visible'
        (Get-Marcados $v).Count | Should -Be 2
    }
    It 'pide solo las claves de lo elegido' {
        Set-Marcados $v @('Git'); "$($v.PanelesClave['sa'].Visibility)" | Should -Be 'Collapsed'
        Set-Marcados $v @('SQL Server 2022 Express'); "$($v.PanelesClave['sa'].Visibility)" | Should -Be 'Visible'
    }
    It 'las claves del USB aparecen ya escritas' { $w = New-Ventana $cat @{ sa = $clave }; (Get-ClavesEscritas $w)['sa'] | Should -BeOfType securestring }
}
Describe 'Get-MotivoBloqueo' {
    It 'sin seleccion' { Get-MotivoBloqueo @() @() @() @{} | Should -Match 'Marca' }
    It 'con bloqueo' { Get-MotivoBloqueo @('Git') @('sin Internet') @() @{} | Should -Match 'Internet' }
    It 'falta una clave' { Get-MotivoBloqueo @('SQL') @() @('sa') @{} | Should -Match 'sa' }
    It 'todo listo' { Get-MotivoBloqueo @('SQL') @() @('sa') @{ sa = $clave } | Should -BeNullOrEmpty }
}
Describe 'Archivos' {
    It 'el arranque es ASCII puro, para irm | iex' { [IO.File]::ReadAllBytes("$PSScriptRoot\..\instalar-lab.ps1") | Where-Object { $_ -gt 127 } | Should -BeNullOrEmpty }
    It 'todo script con acentos lleva BOM' {
        Get-ChildItem "$PSScriptRoot\..\src" -Include *.ps1, *.psm1 -Recurse | Where-Object {
            $b = [IO.File]::ReadAllBytes($_.FullName); ($b | Where-Object { $_ -gt 127 }) -and -not ($b[0] -eq 0xEF -and $b[1] -eq 0xBB)
        } | Should -BeNullOrEmpty
    }
    It 'todos los scripts son validos en PowerShell 5.1' {
        Get-ChildItem "$PSScriptRoot\.." -Include *.ps1, *.psm1 -Recurse | Where-Object FullName -notmatch '\\\.tools\\' | ForEach-Object {
            $e = $null; [void][Management.Automation.Language.Parser]::ParseFile($_.FullName, [ref]$null, [ref]$e); $e
        } | Should -BeNullOrEmpty
    }
}
