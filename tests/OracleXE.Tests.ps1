BeforeAll {
    foreach ($m in 'Catalogo', 'Instalar', 'BasesDatos', 'Pruebas', 'Ejecucion', 'Ventana') { Import-Module "$PSScriptRoot\..\src\$m.psm1" -Force }
    $clave = ConvertTo-SecureString 'oracle1' -AsPlainText -Force
    $cat = Get-Catalogo "$PSScriptRoot\..\config\programas.json"
    $xe = (Get-Seleccion $cat 'Oracle XE 21c')[0]; $free = (Get-Seleccion $cat 'Oracle Free 26ai')[0]
    function Hay($sid) { $script:hay = $sid }
}
Describe 'Oracle XE 21c' {
    BeforeEach {
        $script:hay = ''
        Mock Get-Service -ModuleName BasesDatos { if ("$Name" -eq "OracleService$($script:hay)") { [pscustomobject]@{ Name = "$Name"; Status = 'Running' } } }
        Mock Get-VariableEquipo -ModuleName BasesDatos { }
    }
    It 'XE es la base y Free queda como alternativa' { $xe.base | Should -BeTrue; $free.base | Should -BeFalse; $free.alternativa | Should -BeTrue }
    It 'Todos no marca la alternativa, porque no pueden convivir' {
        $v = New-Ventana $cat @{}; Set-Marcados $v (Get-NombresElegibles $v)
        Get-Marcados $v | Should -Contain 'Oracle XE 21c'; Get-Marcados $v | Should -Not -Contain 'Oracle Free 26ai'
    }
    It 'reconoce el XE ya instalado y no lo reinstala' { Hay 'XE'; (Install-Oracle $xe $clave @() 1).Estado | Should -Be 'YaEstaba' }
    It 'avisa si ya hay Oracle Free' { Hay 'FREE'; (Install-Oracle $xe $clave @() 1).Detalle | Should -Match 'Oracle Free' }
    It 'avisa si ORACLE_HOME impediria instalar' { Mock Get-VariableEquipo -ModuleName BasesDatos { 'C:\viejo' }; (Install-Oracle $xe $clave @() 1).Detalle | Should -Match 'ORACLE_HOME' }
    It 'encuentra el nombre oficial del ZIP' { Set-Content "$TestDrive\OracleXE213_Win64.zip" x; Find-InstaladorLocal $xe "$TestDrive" | Should -Match 'OracleXE213' }
    It 'usa XEInstall.rsp y solo parametros documentados' {
        New-Item -ItemType Directory -Force "$TestDrive\o\response" | Out-Null; Set-Content "$TestDrive\o\setup.exe" x
        Set-Content "$TestDrive\o\response\XEInstall.rsp" 'INSTALLDIR=C:\app\[USERNAME]\product\21.0.0\', 'PASSWORD=', 'LISTENER_PORT=0'
        Compress-Archive "$TestDrive\o\*" "$TestDrive\OracleXE213_Win64.zip" -Force
        Mock Invoke-Proceso -ModuleName BasesDatos { $script:rsp = Get-Content ([regex]::Match($Argumentos, 'RSP_FILE=([^"]+)"').Groups[1].Value)
            Set-Content ([regex]::Match($Argumentos, '/L\*v ([^"]+)"').Groups[1].Value) 'MainEngineThread is returning 0'; $script:hay = 'XE'; [pscustomobject]@{ Codigo = 0; Vencido = $false } }
        (Install-Oracle $xe $clave "$TestDrive" 1).Estado | Should -Be 'Instalado'
        $script:rsp | Should -Contain 'INSTALLDIR=C:\app\LabOracle\product\21.0.0'; $script:rsp | Should -Contain 'PASSWORD=oracle1'
        $script:rsp -join ' ' | Should -Not -Match 'MODIFY_DIRECTORY'
    }
    It 'el Listener se prueba contra XE' {
        Mock Get-Service -ModuleName BasesDatos { [pscustomobject]@{ Name = 'OracleOraDB21Home1TNSListener'; Status = 'Running' } }
        Mock Set-Service -ModuleName BasesDatos { }; Mock Invoke-Sqlplus -ModuleName BasesDatos { 'ORA-01017: invalid username/password' }
        (Repair-ListenerOracle "$TestDrive" 'XE').Estado | Should -Be 'Instalado'
        Should -Invoke Invoke-Sqlplus -ModuleName BasesDatos -ParameterFilter { "$Lineas" -match 'localhost:1521/XE' -and $Sid -eq 'XE' }
        Should -Invoke Set-Service -ModuleName BasesDatos -ParameterFilter { "$Name" -eq 'OracleServiceXE' }
    }
    Context 'descarga automatica' {
        BeforeEach {
            $vacia = "$TestDrive\vacia"; Remove-Item $vacia -Recurse -ErrorAction SilentlyContinue; New-Item -ItemType Directory -Force $vacia | Out-Null
            $p = [pscustomobject]@{ nombre = 'Oracle XE 21c'; origen = 'local'; archivo = 'OracleXE21*.zip'; detectar = @('C:\no\existe'); url = 'https://download.oracle.com/x/OracleXE213_Win64.zip'; sha256 = ('0' * 64) }
            $script:bajado = $null
            Mock Find-InstaladorEscritorio -ModuleName BasesDatos { }
            Mock Save-Archivo -ModuleName BasesDatos { $script:bajado = $Destino; Set-Content $Destino 'x'; $true }
            Mock Invoke-Proceso -ModuleName BasesDatos { throw 'no debe ejecutarse' }
        }
        It 'sin ZIP en el USB lo descarga, y si la huella no coincide no lo instala ni lo deja en el disco' {
            (Install-Oracle $p $clave @($vacia) 1).Detalle | Should -Match 'huella'
            $script:bajado | Should -Not -BeNullOrEmpty; Test-Path $script:bajado | Should -BeFalse
        }
        It 'con el ZIP en el USB no descarga' {
            Set-Content "$vacia\OracleXE213_Win64.zip" x; try { Install-Oracle $p $clave @($vacia) 1 } catch { }
            Should -Invoke Save-Archivo -ModuleName BasesDatos -Times 0
        }
        It 'si la descarga falla lo dice' {
            Mock Save-Archivo -ModuleName BasesDatos { $false }; (Install-Oracle $p $clave @($vacia) 1).Detalle | Should -Match 'no se pudo descargar'
        }
        It 'la revision previa no avisa que falta si se puede descargar' {
            foreach ($f in 'Test-Administrador', 'Test-Internet', 'Test-CuentaLocal') { Mock $f -ModuleName Ejecucion { $true } }
            Mock Get-CarpetasInstaladores -ModuleName Ejecucion { $vacia }
            (Test-Previo @($p) ([pscustomobject]@{ espacioMinimoGB = 1; usuarioAlumno = 'x' })).Avisos | Should -BeNullOrEmpty
        }
        It 'usa el ZIP del Escritorio si es el oficial, sin descargar' {
            $esc = "$TestDrive\Lab Sistemas\Desktop"; New-Item -ItemType Directory -Force $esc | Out-Null; Set-Content "$esc\OracleXE213_Win64.zip" 'oficial'
            $p.sha256 = (Get-FileHash "$esc\OracleXE213_Win64.zip").Hash
            Find-InstaladorEscritorio $p "$TestDrive" | Should -Be "$esc\OracleXE213_Win64.zip"
            Mock Find-InstaladorEscritorio -ModuleName BasesDatos { "$esc\OracleXE213_Win64.zip" }
            Install-Oracle $p $clave @($vacia) 1 | Out-Null; Should -Invoke Save-Archivo -ModuleName BasesDatos -Times 0
            Test-Path "$esc\OracleXE213_Win64.zip" | Should -BeTrue
        }
        It 'ignora un ZIP del Escritorio incompleto o cambiado' {
            $esc = "$TestDrive\Otro\Downloads"; New-Item -ItemType Directory -Force $esc | Out-Null; Set-Content "$esc\OracleXE213_Win64.zip" 'cambiado'
            $p.sha256 = '1' * 64; Find-InstaladorEscritorio $p "$TestDrive" | Should -BeNullOrEmpty
        }
        It 'XE trae enlace oficial y huella' { $xe.url | Should -Match '^https://download\.oracle\.com/'; $xe.sha256 | Should -Match '^[0-9a-f]{64}$' }
    }
}
