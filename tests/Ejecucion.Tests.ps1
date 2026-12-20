BeforeAll {
    foreach ($m in 'Catalogo', 'Instalar', 'Entorno', 'UsuarioLab', 'BasesDatos', 'Pruebas', 'Ejecucion') { Import-Module "$PSScriptRoot\..\src\$m.psm1" -Force }
    $ajustes = [pscustomobject]@{ usuarioAlumno = 'Lab Sistemas'; carpetasInstaladores = @(); carpetaEnUnidades = 'LabInstaladores'; espacioMinimoGB = 20; minutosPorPrograma = 30 }
    $cat = [pscustomobject]@{ extensionesVSCode = @([pscustomobject]@{ id = 'a.b'; base = $true }, [pscustomobject]@{ id = 'c.d'; base = $false }) }
    function P($n, $x = @{}) { [pscustomobject](@{ nombre = $n; origen = 'winget'; id = "id.$n" } + $x) }
}
Describe 'Test-Previo' {
    BeforeEach {
        Mock Test-Administrador -ModuleName Ejecucion { $true }
        Mock Test-Internet -ModuleName Ejecucion { $true }
        Mock Get-EspacioLibreGB -ModuleName Ejecucion { 100 }
        Mock Repair-Winget -ModuleName Ejecucion { $true }
        Mock Test-CuentaLocal -ModuleName Ejecucion { $true }
    }
    It 'todo bien: sin avisos ni bloqueos' { $r = Test-Previo @(P 'A') $ajustes; $r.Avisos | Should -BeNullOrEmpty; $r.Bloqueos | Should -BeNullOrEmpty }
    It 'avisa del instalador local ausente sin bloquear' {
        $l = [pscustomobject]@{ nombre = 'VMware'; origen = 'local'; archivo = @('vm-*.exe'); detectar = @('Q:\x') }
        $r = Test-Previo @($l) $ajustes; $r.Avisos | Should -Match 'VMware'; $r.Bloqueos | Should -BeNullOrEmpty
    }
    It 'bloquea sin administrador' { Mock Test-Administrador -ModuleName Ejecucion { $false }; (Test-Previo @(P 'A') $ajustes).Bloqueos | Should -Match 'administrador' }
    It 'bloquea sin Internet' { Mock Test-Internet -ModuleName Ejecucion { $false }; (Test-Previo @(P 'A') $ajustes).Bloqueos | Should -Match 'Internet' }
    It 'bloquea con poco espacio' { Mock Get-EspacioLibreGB -ModuleName Ejecucion { 5 }; (Test-Previo @(P 'A') $ajustes).Bloqueos | Should -Match '20 GB' }
    It 'bloquea si winget no se puede reparar' { Mock Repair-Winget -ModuleName Ejecucion { $false }; (Test-Previo @(P 'A') $ajustes).Bloqueos | Should -Match 'winget' }
    It 'avisa si falta la cuenta de alumnos' { Mock Test-CuentaLocal -ModuleName Ejecucion { $false }; (Test-Previo @(P 'A') $ajustes).Avisos | Should -Match 'Lab Sistemas' }
}
Describe 'Add-Requisitos' {
    It 'agrega lo que un programa necesita, una sola vez y antes' {
        $c = [pscustomobject]@{ categorias = @([pscustomobject]@{ nombre = 'X'; programas = @((P 'JDK'), (P 'JFLAP' @{ requiere = 'JDK' }), (P 'MARS' @{ requiere = 'JDK' })) }) }
        (Add-Requisitos $c 'JFLAP', 'MARS').nombre | Should -Be @('JDK', 'JFLAP', 'MARS')
    }
}
Describe 'Invoke-Laboratorio' {
    BeforeEach {
        $script:orden = @()
        Mock Install-Programa -ModuleName Ejecucion { $script:orden += $Programa.nombre
            if ($Programa.nombre -eq 'Malo') { New-Resultado 'Malo' 'Fallido' 'x' } else { New-Resultado $Programa.nombre 'Instalado' } }
        Mock Set-EntornoPrograma -ModuleName Ejecucion { }
        Mock Update-EntornoSesion -ModuleName Ejecucion { }
        Mock Send-CambioEntorno -ModuleName Ejecucion { }
        Mock Set-Suspension -ModuleName Ejecucion { $script:orden += "suspension:$Evitar" }
        Mock Register-TareaUsuario -ModuleName Ejecucion { $script:ext = $Extensiones; New-Resultado 'Configuracion' 'Instalado' }
        Mock Start-TareaUsuario -ModuleName Ejecucion { }
        Mock Test-Lenguajes -ModuleName Ejecucion { }
        Mock Set-ClaveMotor -ModuleName Ejecucion { New-Resultado 'Clave' 'Instalado' }
        Mock Grant-AccesoSql -ModuleName Ejecucion { }
        $datos = @{ Catalogo = $cat; Ajustes = $ajustes; Claves = @{}; Registros = "$TestDrive\r" }
    }
    It 'un fallo no detiene el resto y sale primero en el resumen' {
        $r = Invoke-Laboratorio @datos -Seleccion @((P 'A'), (P 'Malo'), (P 'B'))
        $script:orden | Should -Contain 'B'; $r[0].Nombre | Should -Be 'Malo'
    }
    It 'restaura la suspension aunque haya una excepcion' {
        Mock Register-TareaUsuario -ModuleName Ejecucion { throw 'x' }
        Invoke-Laboratorio @datos -Seleccion @(P 'A') | Out-Null
        $script:orden[0] | Should -Be 'suspension:True'; $script:orden[-1] | Should -Be 'suspension:False'
    }
    It 'solo instala extensiones si se eligio VS Code, y solo las base' {
        Invoke-Laboratorio @datos -Seleccion @(P 'Visual Studio Code') | Out-Null; $script:ext | Should -Be 'a.b'
        $script:ext = 'x'; Invoke-Laboratorio @datos -Seleccion @(P 'A') | Out-Null; $script:ext | Should -BeNullOrEmpty
    }
    It 'cambia la clave solo del motor que quedo instalado' {
        $datos.Claves = @{ sa = (ConvertTo-SecureString 'x' -AsPlainText -Force) }
        Invoke-Laboratorio @datos -Seleccion @(P 'A' @{ pideClave = 'sa' }) | Out-Null
        Should -Invoke Set-ClaveMotor -ModuleName Ejecucion -Times 1
        Invoke-Laboratorio @datos -Seleccion @(P 'Malo' @{ pideClave = 'sa' }) | Out-Null
        Should -Invoke Set-ClaveMotor -ModuleName Ejecucion -Times 1
    }
    It 'informa el avance y deja registro' {
        $script:av = @(); Invoke-Laboratorio @datos -Seleccion @((P 'A'), (P 'B')) -AlProgresar { param($x) $script:av += "$($x.Hecho)/$($x.Total) $($x.Texto)" } | Out-Null
        $script:av -join ';' | Should -Match 'A'; Get-ChildItem "$TestDrive\r" -Filter *.csv | Should -Not -BeNullOrEmpty
    }
}
Describe 'Test-Ejemplo' {
    It 'reconoce la salida correcta' { (Test-Ejemplo 'X' "$env:SystemRoot\System32\cmd.exe" '/c echo LAB OK').Estado | Should -Be 'Funciona' }
    It 'sin la salida esperada falla' { (Test-Ejemplo 'X' "$env:SystemRoot\System32\cmd.exe" '/c echo nada').Estado | Should -Be 'No funciona' }
    It 'si el programa no existe falla sin excepcion' { (Test-Ejemplo 'X' '' '').Detalle | Should -Match 'no se encontro' }
}
