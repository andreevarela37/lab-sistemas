BeforeAll {
    Import-Module "$PSScriptRoot\..\src\Instalar.psm1" -Force
    Import-Module "$PSScriptRoot\..\src\UsuarioLab.psm1" -Force
}
Describe 'Register-TareaUsuario' {
    BeforeEach {
        Mock Test-CuentaLocal -ModuleName UsuarioLab { $true }
        Mock Register-ScheduledTask -ModuleName UsuarioLab { }
        $datos = @{ Usuario = 'Lab Sistemas'; Extensiones = @('a.b'); Programas = @(); Npm = @(); Carpeta = "$TestDrive\Con Espacio" }
    }
    It 'crea la tarea para la cuenta, sin privilegios y con la ruta entre comillas' {
        (Register-TareaUsuario @datos).Estado | Should -Be 'Instalado'
        Should -Invoke Register-ScheduledTask -ModuleName UsuarioLab -Times 1 -ParameterFilter {
            $Principal.UserId -match 'Lab Sistemas$' -and "$($Principal.RunLevel)" -eq 'Limited' -and
            $Trigger[0].UserId -match 'Lab Sistemas$' -and $Action[0].Arguments -match '-File "[^"]+TareaUsuario\.ps1"' -and $Action[0].Arguments -match '-Pendientes "[^"]*Con Espacio[^"]*"'
        }
        (Get-Content "$TestDrive\Con Espacio\pendientes.json" -Raw | ConvertFrom-Json).extensiones | Should -Be 'a.b'
    }
    It 'si la cuenta no existe lo dice con claridad' {
        Mock Test-CuentaLocal -ModuleName UsuarioLab { $false }
        $r = Register-TareaUsuario @datos
        $r.Estado | Should -Be 'Fallido'; $r.Detalle | Should -Match "Lab Sistemas"
        Should -Invoke Register-ScheduledTask -ModuleName UsuarioLab -Times 0
    }
}
Describe 'Invoke-PendientesUsuario' {
    BeforeEach {
        $estado = "$TestDrive\resultado.json"; Remove-Item $estado -ErrorAction SilentlyContinue
        $p = [pscustomobject]@{ extensiones = @('ok.uno', 'mala.dos', 'ok.tres'); programas = @(); npm = @() }
        Mock Get-RutaCode -ModuleName UsuarioLab { 'C:\VS Code\bin\code.cmd' }
        $script:malas = 'mala'
        Mock Invoke-Proceso -ModuleName UsuarioLab { [pscustomobject]@{ Codigo = [int][bool]($script:malas -and $Argumentos -match $script:malas); Vencido = $false } }
    }
    It 'una extension fallida no impide las demas' {
        $r = Invoke-PendientesUsuario $p $estado
        $r.hechos | Should -Be @('ext:ok.uno', 'ext:ok.tres'); $r.fallidos | Should -Be 'ext:mala.dos'
    }
    It 'en el siguiente inicio solo reintenta la fallida' {
        Invoke-PendientesUsuario $p $estado; $script:malas = ''
        $script:vistos = @(); Mock Invoke-Proceso -ModuleName UsuarioLab { $script:vistos += $Argumentos; [pscustomobject]@{ Codigo = 0; Vencido = $false } }
        $r = Invoke-PendientesUsuario $p $estado
        $r.fallidos | Should -BeNullOrEmpty
        $script:vistos.Count | Should -Be 1; $script:vistos[0] | Should -Match 'mala\.dos'; $script:vistos[0] | Should -Not -Match 'ok\.uno'
    }
    It 'sin pendientes no ejecuta nada' {
        $script:malas = ''; Invoke-PendientesUsuario $p $estado
        Mock Invoke-Proceso -ModuleName UsuarioLab { throw 'no debia ejecutarse' }
        { Invoke-PendientesUsuario $p $estado } | Should -Not -Throw
    }
    It 'un estado danado no detiene la tarea' {
        Set-Content $estado '{roto'; (Invoke-PendientesUsuario $p $estado).hechos.Count | Should -Be 2
    }
}
