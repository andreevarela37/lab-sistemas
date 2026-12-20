BeforeAll {
    Import-Module "$PSScriptRoot\..\src\Instalar.psm1" -Force
    Import-Module "$PSScriptRoot\..\src\BasesDatos.psm1" -Force
    $texto = 'a@b''c d$1'
    $clave = ConvertTo-SecureString $texto -AsPlainText -Force
}
Describe 'Read-Claves' {
    It 'lee claves.json de la primera carpeta que lo tenga' {
        Set-Content "$TestDrive\claves.json" '{"sa":"x @1","SYSTEM":"y"}'
        $c = Read-Claves 'Q:\nada', "$TestDrive"
        ConvertTo-Texto $c['sa'] | Should -Be 'x @1'; $c['SYSTEM'] | Should -BeOfType securestring
    }
    It 'sin archivo devuelve vacio' { (Read-Claves 'Q:\nada').Count | Should -Be 0 }
    It 'claves.json esta ignorado por Git' { Get-Content "$PSScriptRoot\..\.gitignore" | Should -Contain 'claves.json' }
}
Describe 'SQL Server' {
    BeforeEach {
        Mock Get-InstanciaSql -ModuleName BasesDatos { [pscustomobject]@{ Nombre = 'SQLEXPRESS'; Servidor = '.\SQLEXPRESS'; Servicio = 'MSSQL$SQLEXPRESS'; Registro = 'HKLM:\x' } }
        Mock Enable-ModoMixto -ModuleName BasesDatos { }
        $script:sql = @(); Mock Invoke-Sql -ModuleName BasesDatos { $script:sql += $Consulta }
    }
    It 'la clave llega intacta como literal' {
        (Set-ClaveMotor 'sa' $clave).Estado | Should -Be 'Instalado'
        ($script:sql -join "`n") | Should -Match ([regex]::Escape("PASSWORD = N'a@b''c d`$1'"))
        Should -Invoke Enable-ModoMixto -ModuleName BasesDatos -Times 1
    }
    It 'el error no revela la clave' {
        Mock Invoke-Sql -ModuleName BasesDatos { throw "fallo cerca de $Consulta" }
        $r = Set-ClaveMotor 'sa' $clave
        $r.Estado | Should -Be 'Fallido'; "$($r.Detalle)" | Should -Not -Match 'a@b'
    }
}
Describe 'PostgreSQL' {
    It 'la clave va por el entorno, no por los argumentos' {
        Mock Get-RutaPsql -ModuleName BasesDatos { 'psql.exe' }
        Mock Invoke-Proceso -ModuleName BasesDatos { [pscustomobject]@{ Codigo = 0; Vencido = $false } }
        (Set-ClaveMotor 'postgres' $clave).Estado | Should -Be 'Instalado'
        Should -Invoke Invoke-Proceso -ModuleName BasesDatos -Times 1 -ParameterFilter { $Argumentos -notmatch 'a@b' -and $Entorno.LAB_CLAVE -eq $texto }
    }
}
Describe 'Oracle' {
    It 'completa el archivo de respuesta sin tocar lo demas' {
        $r = Edit-Respuesta @('#nota', 'INSTALLDIR=C:\app\[USERNAME]\x', 'PASSWORD=passwordvalue', 'CHAR_SET=AL32UTF8') @{ INSTALLDIR = 'C:\app\LabOracle'; PASSWORD = $texto; MODIFY_DIRECTORY_PERMISSIONS = 'TRUE' }
        $r | Should -Contain '#nota'; $r | Should -Contain 'INSTALLDIR=C:\app\LabOracle'; $r | Should -Contain "PASSWORD=$texto"
        $r | Should -Contain 'CHAR_SET=AL32UTF8'; $r | Should -Contain 'MODIFY_DIRECTORY_PERMISSIONS=TRUE'
    }
    It 'no pasa la clave por argumentos y borra los temporales' {
        New-Item -ItemType Directory -Force "$TestDrive\o\response" | Out-Null
        Set-Content "$TestDrive\o\setup.exe" x; Set-Content "$TestDrive\o\response\FREEInstall.rsp" 'PASSWORD=p'
        Compress-Archive "$TestDrive\o\*" "$TestDrive\oracle-free.zip" -Force
        Mock Test-OracleListo -ModuleName BasesDatos { $script:lanzado }
        $script:lanzado = $false
        Mock Invoke-Proceso -ModuleName BasesDatos { $script:arg = $Argumentos; $script:rsp = [regex]::Match($Argumentos, 'RSP_FILE=([^"\\]+(\\[^"\\]+)*)').Groups[1].Value
            $script:contenido = Get-Content $script:rsp; $script:lanzado = $true
            Set-Content (Join-Path (Split-Path (Split-Path $script:rsp)) 'lab-setup.log') 'MSI (s): MainEngineThread is returning 0'; [pscustomobject]@{ Codigo = 0; Vencido = $false } }
        $p = [pscustomobject]@{ nombre = 'Oracle Database'; archivo = @('*oracle*free*.zip') }
        (Install-Oracle $p $clave "$TestDrive" 1).Estado | Should -Be 'Instalado'
        $script:arg | Should -Not -Match 'a@b'; $script:contenido | Should -Contain "PASSWORD=$texto"; $script:rsp | Should -Not -Exist
    }
    It 'lee el final del registro en cualquier idioma' {
        Set-Content "$TestDrive\l.log" 'Estado de exito', 'MSI (s) (AC:10): MainEngineThread is returning 1603' -Encoding Unicode
        Get-FinMsi "$TestDrive\l.log" | Should -Be 1603; Get-FinMsi "$TestDrive\nada.log" | Should -BeNullOrEmpty
    }
    It 'sin clave no instala' { (Install-Oracle ([pscustomobject]@{ nombre = 'O'; archivo = 'x' }) $null "$TestDrive" 1).Detalle | Should -Match 'clave' }
}
