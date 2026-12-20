Set-StrictMode -Version 2
Import-Module "$PSScriptRoot\Catalogo.psm1" -DisableNameChecking
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

$script:NombresClave = [ordered]@{ sa = 'Clave de sa (SQL Server)'; SYSTEM = 'Clave de SYSTEM (Oracle)'; postgres = 'Clave de postgres' }

function New-Ventana($Catalogo, [hashtable]$Claves = @{}) {
    $xaml = [IO.File]::ReadAllText("$PSScriptRoot\Ventana.xaml", [Text.Encoding]::UTF8)
    $w = [Windows.Markup.XamlReader]::Parse($xaml)
    $v = @{ Ventana = $w; Casillas = [ordered]@{}; Categorias = @{}; Tarjetas = @{}; Programas = @{}; PanelesClave = @{}; CajasClave = @{}
        Bloqueos = @('Revisando el equipo...'); Pausa = $false; Corriendo = $false; AlCambiar = $null }
    foreach ($n in 'Equipo', 'Barra', 'Buscar', 'Materias', 'Base', 'Todos', 'Limpiar', 'Archivos', 'Claves', 'Ejecutar', 'TodasExtensiones', 'Reiniciar', 'Avance', 'Estado', 'ZonaProgramas', 'Tarjetas', 'Resultados') {
        $v["ui$n"] = $w.FindName($n)
    }
    $v.uiEquipo.Text = $env:COMPUTERNAME

    foreach ($c in $Catalogo.categorias) {
        $panel = New-Object Windows.Controls.StackPanel
        $titulo = New-Object Windows.Controls.CheckBox -Property @{ Content = $c.nombre; FontWeight = 'SemiBold'; FontSize = 14; Margin = '0,0,0,6'; Tag = @{ V = $v; Categoria = $c.nombre } }
        $titulo.Add_Click({ param($s, $e) Switch-Categoria $s.Tag.V $s.Tag.Categoria })
        [void]$panel.Children.Add($titulo)
        foreach ($p in $c.programas) {
            $manual = Get-Campo $p 'manual' $false
            $k = New-Object Windows.Controls.CheckBox -Property @{ Content = $p.nombre + $(if ($manual) { ' (manual)' }); IsEnabled = -not $manual; Tag = $v }
            $nota = Get-Campo $p 'nota'
            if ($nota) { $k.ToolTip = $nota; [Windows.Controls.ToolTipService]::SetShowOnDisabled($k, $true) }
            $k.Add_Checked({ param($s, $e) Update-Vista $s.Tag })
            $k.Add_Unchecked({ param($s, $e) Update-Vista $s.Tag })
            $v.Casillas[$p.nombre] = $k; $v.Programas[$p.nombre] = $p
            [void]$panel.Children.Add($k)
        }
        $borde = New-Object Windows.Controls.Border -Property @{ Child = $panel; Width = 268; Margin = '0,0,12,12'; Padding = '14,12'; Background = 'White'; BorderBrush = '#D5DCE6'; BorderThickness = 1; CornerRadius = 4; VerticalAlignment = 'Top' }
        $v.Categorias[$c.nombre] = $titulo; $v.Tarjetas[$c.nombre] = $borde
        [void]$v.uiTarjetas.Children.Add($borde)
    }

    foreach ($k in $script:NombresClave.Keys) {
        $fila = New-Object Windows.Controls.StackPanel -Property @{ Orientation = 'Horizontal'; Margin = '0,0,20,4' }
        [void]$fila.Children.Add((New-Object Windows.Controls.TextBlock -Property @{ Text = $script:NombresClave[$k]; Margin = '0,0,8,0'; VerticalAlignment = 'Center' }))
        $caja = New-Object Windows.Controls.PasswordBox -Property @{ Width = 130; Padding = '4,3'; Tag = $v }
        if ($Claves[$k]) { $caja.Password = (New-Object Net.NetworkCredential '', $Claves[$k]).Password }
        $caja.Add_PasswordChanged({ param($s, $e) Update-Vista $s.Tag })
        [void]$fila.Children.Add($caja)
        $v.PanelesClave[$k] = $fila; $v.CajasClave[$k] = $caja
        [void]$v.uiClaves.Children.Add($fila)
    }

    foreach ($m in $Catalogo.materias.PSObject.Properties.Name) { [void]$v.uiMaterias.Items.Add($m) }
    $v.uiMaterias.Tag = @{ V = $v; Catalogo = $Catalogo }
    $v.uiMaterias.Add_SelectionChanged({ param($s, $e) if ($s.SelectedItem) { Add-Materia $s.Tag.V $s.Tag.Catalogo $s.SelectedItem } })
    $v.uiBuscar.Tag = $v; $v.uiBuscar.Add_TextChanged({ param($s, $e) Set-Filtro $s.Tag $s.Text })
    foreach ($b in 'uiBase', 'uiTodos', 'uiLimpiar') { $v[$b].Tag = $v }
    $v.uiBase.Add_Click({ param($s, $e) Set-Marcados $s.Tag (Get-NombresBase $s.Tag) })
    $v.uiTodos.Add_Click({ param($s, $e) Set-Marcados $s.Tag (Get-NombresElegibles $s.Tag) })
    $v.uiLimpiar.Add_Click({ param($s, $e) Set-Marcados $s.Tag @() })
    $v.uiArchivos.Tag = "$PSScriptRoot\VerLimpieza.ps1"
    $v.uiArchivos.Add_Click({ param($s, $e) Start-Process "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList "-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$($s.Tag)`"" })

    Set-Marcados $v (Get-NombresBase $v)
    $v
}

function Get-NombresBase($V) { @($V.Programas.Values | Where-Object { Get-Campo $_ 'base' $false } | ForEach-Object nombre) }
function Get-NombresElegibles($V) { @($V.Casillas.Keys | Where-Object { $V.Casillas[$_].IsEnabled -and -not (Get-Campo $V.Programas[$_] 'alternativa' $false) }) }
function Get-Marcados($V) { foreach ($n in $V.Casillas.Keys) { if ($V.Casillas[$n].IsChecked) { $n } } }

function Set-Marcados($V, [string[]]$Nombres) {
    $V.Pausa = $true
    foreach ($n in $V.Casillas.Keys) { $V.Casillas[$n].IsChecked = $V.Casillas[$n].IsEnabled -and $n -in $Nombres }
    $V.Pausa = $false
    Update-Vista $V
}

# Marca los programas de la materia y lo que estos requieren, sin tocar el resto.
function Add-Materia($V, $Catalogo, [string]$Materia) {
    $nuevos = @(Get-ProgramasDeMateria $Catalogo $Materia)
    $nuevos += @($nuevos | ForEach-Object { Get-Campo $V.Programas[$_] 'requiere' @() })
    Set-Marcados $V (@(Get-Marcados $V) + $nuevos)
}

function Get-CasillasDe($V, [string]$Categoria) {
    foreach ($n in $V.Casillas.Keys) { if ($V.Programas[$n].categoria -eq $Categoria -and $V.Casillas[$n].IsEnabled -and -not (Get-Campo $V.Programas[$n] 'alternativa' $false)) { $V.Casillas[$n] } }
}

function Switch-Categoria($V, [string]$Categoria) {
    $hijas = @(Get-CasillasDe $V $Categoria)
    $marcar = [bool]@($hijas | Where-Object { -not $_.IsChecked })
    $V.Pausa = $true
    foreach ($h in $hijas) { $h.IsChecked = $marcar }
    $V.Pausa = $false
    Update-Vista $V
}

function Set-Filtro($V, [string]$Texto) {
    foreach ($c in $V.Tarjetas.Keys) {
        $alguna = $false
        foreach ($n in $V.Casillas.Keys) {
            if ($V.Programas[$n].categoria -ne $c) { continue }
            $ver = -not $Texto -or $n.IndexOf($Texto, [StringComparison]::CurrentCultureIgnoreCase) -ge 0
            $V.Casillas[$n].Visibility = if ($ver) { 'Visible' } else { 'Collapsed' }
            $alguna = $alguna -or $ver
        }
        $V.Tarjetas[$c].Visibility = if ($alguna) { 'Visible' } else { 'Collapsed' }
    }
}

function Get-ClavesPedidas($V) { @(Get-Marcados $V | ForEach-Object { Get-Campo $V.Programas[$_] 'pideClave' } | Where-Object { $_ } | Select-Object -Unique) }

function Get-ClavesEscritas($V) {
    $r = @{}
    foreach ($k in $V.CajasClave.Keys) { if ($V.CajasClave[$k].SecurePassword.Length) { $r[$k] = $V.CajasClave[$k].SecurePassword } }
    $r
}

# Texto que explica por que no se puede empezar; nada si todo esta listo.
function Get-MotivoBloqueo([string[]]$Marcados, [string[]]$Bloqueos, [string[]]$Pedidas, [hashtable]$Escritas) {
    if ($Bloqueos) { return $Bloqueos -join '. ' }
    if (-not $Marcados) { return 'Marca al menos un programa' }
    $faltan = @($Pedidas | Where-Object { $_ -and -not $Escritas[$_] })
    if ($faltan) { return "Escribe la clave de: $($faltan -join ', ')" }
}

function Update-Vista($V) {
    if ($V.Pausa -or $V.Corriendo) { return }
    foreach ($c in @($V.Categorias.Keys)) {
        $hijas = @(Get-CasillasDe $V $c)
        $si = @($hijas | Where-Object IsChecked).Count
        $V.Categorias[$c].IsChecked = if ($si -eq 0) { $false } elseif ($si -eq $hijas.Count) { $true } else { $null }
    }
    $pedidas = @(Get-ClavesPedidas $V)
    foreach ($k in $V.PanelesClave.Keys) { $V.PanelesClave[$k].Visibility = if ($k -in $pedidas) { 'Visible' } else { 'Collapsed' } }
    $m = @(Get-Marcados $V)
    $motivo = Get-MotivoBloqueo $m $V.Bloqueos $pedidas (Get-ClavesEscritas $V)
    $V.uiEjecutar.IsEnabled = -not $motivo
    $V.uiEstado.Text = if ($motivo) { $motivo } else { "$($m.Count) programas elegidos. Al pulsar RUN TWEAKS no hace falta hacer nada m$([char]0xE1)s." }
}

# Marca en la lista los programas cuyo instalador local no esta disponible.
function Set-Faltantes($V, [string[]]$Nombres) {
    $V.Pausa = $true
    foreach ($n in $Nombres) {
        $k = $V.Casillas[$n]
        $k.Content = "$n (falta instalador)"; $k.Foreground = '#A34700'; $k.IsChecked = $false; $k.IsEnabled = $false
        $k.ToolTip = "Copia $($V.Programas[$n].archivo -join ' o ') en la carpeta LabInstaladores del USB y vuelve a abrir"
        [Windows.Controls.ToolTipService]::SetShowOnDisabled($k, $true)
    }
    $V.Pausa = $false
    Update-Vista $V
}

# Ejecuta en segundo plano para que la ventana no se congele.
function Start-Fondo([scriptblock]$Codigo, [hashtable]$Datos) {
    $rs = [runspacefactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'; $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript($Codigo.ToString()).AddArgument($Datos)
    $Datos.Listo = $false; $Datos.Error = $null
    @{ PS = $ps; Espera = $ps.BeginInvoke(); Datos = $Datos }
}

# Datos que comparten la ventana y el trabajo en segundo plano.
function New-DatosVentana([string]$Src, $Catalogo, $Ajustes) {
    [hashtable]::Synchronized(@{ Src = $Src; Catalogo = $Catalogo; Ajustes = $Ajustes; Previo = $null; Faltantes = @(); Listo = $false; Error = $null
        Nombres = @(); Claves = @{}; TodasExtensiones = $false; Avance = $null; Resultados = $null })
}

function Get-TextoFinal($Resultados) {
    $r = @($Resultados)
    $mal = @($r | Where-Object Estado -in 'Fallido', 'No funciona').Count
    $pend = @($r | Where-Object Estado -eq 'Omitido').Count
    "Terminado: $($r.Count - $mal - $pend) bien, $mal con problemas, $pend pendiente(s) para Lab Sistemas o a mano. " +
        $(if (@($r | Where-Object Reiniciar)) { 'Reinicia el equipo para completar la instalaci' + [char]0xF3 + 'n. ' }) + 'El registro queda en C:\Program Files\LabSistemas\registros.'
}

function Show-Laboratorio($Catalogo, $Ajustes, [hashtable]$Claves) {
    $v = New-Ventana $Catalogo $Claves
    $w = $v.Ventana
    $datos = New-DatosVentana $PSScriptRoot $Catalogo $Ajustes
    $estado = @{ V = $v; Datos = $datos; Fase = 'revision'; Tarea = $null }

    $estado.Tarea = Start-Fondo {
        param($d)
        try {
            Import-Module "$($d.Src)\Ejecucion.psm1" -DisableNameChecking
            $todo = @(Get-TodosLosProgramas $d.Catalogo)
            $d.Previo = Test-Previo $todo $d.Ajustes
            $c = Get-CarpetasInstaladores $d.Ajustes
            $d.Faltantes = @(Get-Faltantes $todo $c | ForEach-Object nombre)
        } catch { $d.Error = $_.Exception.Message } finally { $d.Listo = $true }
    } $datos

    $reloj = New-Object Windows.Threading.DispatcherTimer -Property @{ Interval = [timespan]::FromMilliseconds(400); Tag = $estado }
    $reloj.Add_Tick({ param($s, $e) Step-Laboratorio $s.Tag })
    $v.uiEjecutar.Tag = $estado
    $v.uiEjecutar.Add_Click({ param($s, $e) Start-Laboratorio $s.Tag })
    $w.Tag = $estado
    $w.Add_Closing({ param($s, $e) if ($s.Tag.V.Corriendo) { $e.Cancel = $true; $s.Tag.V.uiEstado.Text = "La instalaci$([char]0xF3)n sigue en marcha; espera a que termine para cerrar." } })
    $reloj.Start()
    [void]$w.ShowDialog()
    $reloj.Stop()
}

function Start-Laboratorio($E) {
    $v = $E.V
    if ($v.Corriendo) { return }
    $v.Corriendo = $true
    foreach ($n in 'uiEjecutar', 'uiBarra', 'uiZonaProgramas', 'uiClaves', 'uiTodasExtensiones') { $v[$n].IsEnabled = $false }
    $d = $E.Datos
    $d.Nombres = @(Get-Marcados $v); $d.Claves = Get-ClavesEscritas $v; $d.TodasExtensiones = [bool]$v.uiTodasExtensiones.IsChecked
    $d.Avance = $null; $d.Resultados = $null
    $E.Fase = 'instalar'
    $E.Tarea = Start-Fondo {
        param($d)
        try {
            Import-Module "$($d.Src)\Ejecucion.psm1" -DisableNameChecking
            $sel = Add-Requisitos $d.Catalogo $d.Nombres
            $d.Resultados = @(Invoke-Laboratorio -Catalogo $d.Catalogo -Seleccion $sel -Ajustes $d.Ajustes -Claves $d.Claves -TodasLasExtensiones:$d.TodasExtensiones -AlProgresar { param($a) $d.Avance = $a })
        } catch { $d.Error = $_.Exception.Message } finally { $d.Listo = $true }
    } $d
}

function Step-Laboratorio($E) {
    $v = $E.V; $d = $E.Datos
    if ($E.Fase -eq 'instalar' -and $d.Avance) {
        $v.uiAvance.Maximum = $d.Avance.Total; $v.uiAvance.Value = $d.Avance.Hecho
        $v.uiEstado.Text = "$($d.Avance.Hecho) de $($d.Avance.Total)  $($d.Avance.Texto)"
    }
    if ($E.Fase -eq 'fin' -or -not $d.Listo) { return }
    $E.Tarea.PS.Dispose(); $d.Listo = $false
    if ($E.Fase -eq 'revision') {
        $E.Fase = 'lista'
        $v.Bloqueos = if ($d.Error) { @("No se pudo revisar el equipo: $($d.Error)") } else { @($d.Previo.Bloqueos) }
        if ($d.Error) { Update-Vista $v; return }
        Set-Faltantes $v @($d.Faltantes)
        $cuenta = @($d.Previo.Avisos | Where-Object { $_ -match 'cuenta' })
        if ($cuenta -and $v.uiEjecutar.IsEnabled) { $v.uiEstado.Text += " Aviso: $($cuenta -join '. ')." }
        return
    }
    if ($E.Fase -eq 'instalar') {
        $E.Fase = 'fin'; $v.Corriendo = $false
        $v.uiAvance.Value = $v.uiAvance.Maximum
        if ($d.Error) { $v.uiEstado.Text = "Se detuvo por un error: $($d.Error)"; return }
        $v.uiResultados.ItemsSource = @($d.Resultados)
        $v.uiZonaProgramas.Visibility = 'Collapsed'; $v.uiResultados.Visibility = 'Visible'
        $v.uiEstado.Text = Get-TextoFinal $d.Resultados
        if ($v.uiReiniciar.IsChecked) { & "$env:SystemRoot\System32\shutdown.exe" /r /t 60 /c 'Laboratorio de Sistemas: instalacion terminada' }
    }
}

Export-ModuleMember -Function *
