BeforeAll {
    foreach ($m in 'Catalogo', 'Instalar', 'BasesDatos', 'Ejecucion') { Import-Module "$PSScriptRoot\..\src\$m.psm1" -Force }
    $cat = Get-Catalogo "$PSScriptRoot\..\config\programas.json"
    $pt = (Get-Seleccion $cat 'Cisco Packet Tracer')[0]; $vm = (Get-Seleccion $cat 'VMware Workstation Pro')[0]
    function Firma($estado, $sujeto) { [pscustomobject]@{ Status = $estado; SignerCertificate = [pscustomobject]@{ Subject = $sujeto } } }
}
Describe 'Carpeta LabInstaladores del Escritorio' {
    BeforeEach {
        $u = "$TestDrive\u"; $c = "$u\Lab Sistemas\Desktop\LabInstaladores"; New-Item -ItemType Directory -Force $c | Out-Null
        Set-Content "$c\CiscoPacketTracer_900_win_64bit.exe" x; Set-Content "$c\VMware-Workstation-Full-26H1.exe" x
        Mock Get-AuthenticodeSignature -ModuleName Catalogo { if ("$LiteralPath" -like '*Cisco*') { Firma 'Valid' 'CN="Cisco Systems, Inc.", O="Cisco Systems, Inc.", C=US' } else { Firma 'Valid' 'CN="Broadcom Inc", O=Broadcom Inc, C=US' } }
    }
    It 'encuentra Packet Tracer y VMware si la firma es del fabricante' {
        Find-InstaladorEscritorio $pt $u | Should -Be "$c\CiscoPacketTracer_900_win_64bit.exe"
        Find-InstaladorEscritorio $vm $u | Should -Be "$c\VMware-Workstation-Full-26H1.exe"
    }
    It 'rechaza una firma invalida' {
        Mock Get-AuthenticodeSignature -ModuleName Catalogo { Firma 'HashMismatch' 'O="Cisco Systems, Inc."' }; Find-InstaladorEscritorio $pt $u | Should -BeNullOrEmpty
    }
    It 'rechaza una firma valida de otro, aunque imite el nombre' {
        Mock Get-AuthenticodeSignature -ModuleName Catalogo { Firma 'Valid' 'CN=Cisco Systems, O=Otra Empresa, C=US' }; Find-InstaladorEscritorio $pt $u | Should -BeNullOrEmpty
    }
    It 'encuentra el ZIP de Oracle dentro de la carpeta' {
        Set-Content "$c\OracleXE213_Win64.zip" 'o'; $o = [pscustomobject]@{ archivo = @('OracleXE21*.zip'); sha256 = (Get-FileHash "$c\OracleXE213_Win64.zip").Hash }
        Find-InstaladorEscritorio $o $u | Should -Be "$c\OracleXE213_Win64.zip"
    }
    It 'la revision previa no avisa que falta si esta en el Escritorio' {
        foreach ($f in 'Test-Administrador', 'Test-Internet', 'Test-CuentaLocal') { Mock $f -ModuleName Ejecucion { $true } }
        Mock Get-CarpetasInstaladores -ModuleName Ejecucion { 'C:\no-existe' }; Mock Test-Detectado -ModuleName Ejecucion { $false }
        Mock Find-InstaladorEscritorio -ModuleName Ejecucion { 'C:\x.exe' }
        (Test-Previo @($pt) ([pscustomobject]@{ espacioMinimoGB = 1; usuarioAlumno = 'x' })).Avisos | Should -BeNullOrEmpty
    }
}
Describe 'Get-Faltantes' {
    It 'no marca como faltante lo descargable, lo del Escritorio, lo instalado ni lo manual' {
        Mock Test-Detectado -ModuleName Ejecucion { $Programa.nombre -eq 'ya' }
        Mock Find-InstaladorEscritorio -ModuleName Ejecucion { if ($Programa.nombre -eq 'escritorio') { 'C:\x.exe' } }
        $p = foreach ($n in 'descarga', 'escritorio', 'ya', 'manual', 'falta') { [pscustomobject]@{ nombre = $n; origen = 'local'; archivo = @('zz*.exe'); manual = ($n -eq 'manual') } }
        $p[0] | Add-Member url 'https://x.org/a.zip'
        (Get-Faltantes $p @('C:\no-existe')).nombre | Should -Be 'falta'
    }
    It 'la ventana usa la misma comprobacion que la revision previa' {
        (Get-Content "$PSScriptRoot\..\src\Ventana.psm1" -Raw) | Should -Match 'Get-Faltantes'
    }
}
