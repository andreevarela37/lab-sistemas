# El instructor ejecuta todo desde Lab Sistemas; nada debe quedar para otro inicio de sesion.
BeforeAll {
    foreach ($m in 'Catalogo', 'Instalar', 'Entorno', 'UsuarioLab', 'BasesDatos', 'Pruebas', 'Ejecucion') { Import-Module "$PSScriptRoot\..\src\$m.psm1" -Force }
    $clave = ConvertTo-SecureString 'secreta' -AsPlainText -Force
}
Describe 'Start-TareaUsuario' {
    BeforeEach {
        Mock Start-ScheduledTask -ModuleName UsuarioLab { }
        Mock Start-Sleep -ModuleName UsuarioLab { }
        Mock Test-SesionAbierta -ModuleName UsuarioLab { $true }
        Mock Get-ScheduledTask -ModuleName UsuarioLab { [pscustomobject]@{ State = 'Ready' } }
        Mock Get-PerfilDe -ModuleName UsuarioLab { "$TestDrive\p" }
        New-Item -ItemType Directory -Force "$TestDrive\p\AppData\Local\LabSistemas" | Out-Null
        $f = "$TestDrive\p\AppData\Local\LabSistemas\resultado.json"
    }
    It 'con la sesion abierta la ejecuta ya y devuelve el resultado' {
        Set-Content $f '{"hechos":["ext:a.b","app:P"],"fallidos":[]}'
        (Start-TareaUsuario 'Lab Sistemas').hechos | Should -Contain 'app:P'
        Should -Invoke Start-ScheduledTask -ModuleName UsuarioLab -Times 1
    }
    It 'sin sesion abierta la deja para el siguiente inicio' {
        Mock Test-SesionAbierta -ModuleName UsuarioLab { $false }
        Start-TareaUsuario 'Lab Sistemas' | Should -BeNullOrEmpty
        Should -Invoke Start-ScheduledTask -ModuleName UsuarioLab -Times 0
    }
    It 'un resultado anterior no se toma por nuevo' {
        Set-Content $f '{"hechos":["viejo"],"fallidos":[]}'; (Get-Item $f).LastWriteTime = (Get-Date).AddDays(-1)
        Start-TareaUsuario 'Lab Sistemas' | Should -BeNullOrEmpty
    }
}
Describe 'Test-SesionAbierta' {
    BeforeEach { Mock Get-CimInstance -ModuleName UsuarioLab { [pscustomobject]@{ Name = 'explorer.exe' } } }
    It 'tolera un proceso cuyo dueno no se puede leer' {
        Mock Get-DuenoProceso -ModuleName UsuarioLab { }; Test-SesionAbierta 'Lab Sistemas' | Should -BeFalse
    }
    It 'reconoce la sesion de Lab Sistemas' { Mock Get-DuenoProceso -ModuleName UsuarioLab { 'Lab Sistemas' }; Test-SesionAbierta 'Lab Sistemas' | Should -BeTrue }
}
Describe 'Merge-ResultadoUsuario' {
    It 'convierte lo pendiente en instalado o fallido' {
        $r = @((New-Resultado 'Postman' 'Omitido'), (New-Resultado 'Ollama' 'Omitido'), (New-Resultado 'Git' 'Instalado'))
        $p = @([pscustomobject]@{ nombre = 'Postman'; id = 'P.P' }, [pscustomobject]@{ nombre = 'Ollama'; id = 'O.O' })
        $x = Merge-ResultadoUsuario $r $p ([pscustomobject]@{ hechos = @('app:P.P', 'ext:a.b'); fallidos = @('app:O.O', 'ext:c.d') })
        $r[0].Estado | Should -Be 'Instalado'; $r[1].Estado | Should -Be 'Fallido'
        $x.Estado | Should -Be 'Fallido'; $x.Detalle | Should -Match 'c\.d'; $x.Detalle | Should -Not -Match 'a\.b'
    }
}
Describe 'Listener de Oracle' {
    BeforeEach {
        $script:ok = @($true); $script:i = 0
        Mock Get-Service -ModuleName BasesDatos { [pscustomobject]@{ Name = 'OracleOraDBTNSListener'; Status = 'Running' } }
        Mock Set-Service -ModuleName BasesDatos { }; Mock Start-Service -ModuleName BasesDatos { }; Mock Restart-Service -ModuleName BasesDatos { }
        Mock Start-Sleep -ModuleName BasesDatos { }
        Mock Register-Oracle -ModuleName BasesDatos { }
        Mock Test-ListenerOracle -ModuleName BasesDatos { $v = $script:ok[[math]::Min($script:i, $script:ok.Count - 1)]; $script:i++; $v }
        $net = "$TestDrive\net"; New-Item -ItemType Directory -Force $net | Out-Null
        Set-Content "$net\listener.ora" '(ADDRESS = (PROTOCOL = TCP)(HOST = PC-VIEJA)(PORT = 1521))'
        Set-Content "$net\tnsnames.ora" '(ADDRESS = (PROTOCOL = TCP)(HOST = PC-VIEJA)(PORT = 1521))'
        $datos = @{ Raiz = $net }
    }
    It 'si funciona no toca la configuracion y queda automatico' {
        (Repair-ListenerOracle @datos).Estado | Should -Be 'Instalado'
        Get-Content "$net\listener.ora" | Should -Match 'PC-VIEJA'
        Should -Invoke Set-Service -ModuleName BasesDatos -ParameterFilter { $StartupType -eq 'Automatic' }
    }
    It 'si falla por un nombre de equipo anterior lo corrige y guarda copia' {
        $script:ok = @($false, $true)
        $r = Repair-ListenerOracle @datos
        $r.Estado | Should -Be 'Instalado'; $r.Detalle | Should -Match 'reparado'
        Get-Content "$net\listener.ora" | Should -Match 'HOST = localhost\)\(PORT = 1521'; Get-Content "$net\tnsnames.ora" | Should -Match 'HOST = localhost'
        Get-Content "$net\listener.ora.lab" | Should -Match 'PC-VIEJA'
    }
    It 'si sigue fallando dice por que' {
        $script:ok = @($false); Mock Get-DuenoPuerto -ModuleName BasesDatos { 'otro.exe' }
        $r = Repair-ListenerOracle @datos; $r.Estado | Should -Be 'Fallido'; $r.Detalle | Should -Match '1521.*otro\.exe'
    }
    It 'si no existe el servicio lo dice' { Mock Get-Service -ModuleName BasesDatos { }; (Repair-ListenerOracle @datos).Detalle | Should -Match 'no existe' }
    It 'un Oracle anterior se detecta antes de instalar' {
        Mock Get-Service -ModuleName BasesDatos { if ($Name -eq 'OracleServiceXE') { [pscustomobject]@{ Name = $Name; Status = 'Running' } } }
        (Install-Oracle ([pscustomobject]@{ nombre = 'Oracle Database'; archivo = 'x' }) $clave "$TestDrive" 1).Detalle | Should -Match 'XE'
    }
}
Describe 'Sesion real' {
    It 'lee el dueno de un proceso de verdad' {
        $p = Get-CimInstance Win32_Process -Filter "ProcessId=$PID"
        Get-DuenoProceso $p | Should -Be ([Security.Principal.WindowsIdentity]::GetCurrent().Name -split '\\')[-1]
    }
}
