param([switch]$SelfTest, [string]$ExistingDb, [int]$OrderId = 1)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$python = (Get-Command python.exe -ErrorAction SilentlyContinue | Where-Object Source -NotLike '*WindowsApps*' | Select-Object -First 1).Source
if (!$python) { $python = 'C:\Program Files\PostgreSQL\18\pgAdmin 4\python\python.exe' }
$sessionDb = Join-Path $PSScriptRoot ('local\window-' + [guid]::NewGuid().ToString('N') + '.db')
if ($ExistingDb) { $sessionDb = (Resolve-Path -LiteralPath $ExistingDb).Path }
function Store([string[]]$arguments) {
    $start = New-Object Diagnostics.ProcessStartInfo
    $start.FileName = $python
    $start.Arguments = '"' + "$PSScriptRoot\src\warehouse.py" + '" --db "' + $sessionDb + '" ' + ($arguments -join ' ')
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.StandardOutputEncoding = [Text.Encoding]::UTF8
    $start.StandardErrorEncoding = [Text.Encoding]::UTF8
    $proc = [Diagnostics.Process]::Start($start)
    try {
        $out = $proc.StandardOutput.ReadToEndAsync()
        $err = $proc.StandardError.ReadToEndAsync()
        $proc.WaitForExit()
        if ($proc.ExitCode) { throw $err.Result.Trim() }
        return $out.Result.Trim()
    } finally { $proc.Dispose() }
}
$form = New-Object Windows.Forms.Form
$form.Text = 'Кондитерский склад — учебная практика'
$form.ClientSize = New-Object Drawing.Size(860,638)
$form.FormBorderStyle = 'FixedSingle'
$form.MaximizeBox = $false
$form.StartPosition = 'CenterScreen'
$form.AutoScaleMode = 'Dpi'
$form.Font = New-Object Drawing.Font('Segoe UI',10)
function Control($kind,$x,$y,$w,$h,$caption) {
    $c = New-Object ("Windows.Forms." + $kind)
    $c.SetBounds($x,$y,$w,$h)
    $c.Text = $caption
    $form.Controls.Add($c)
    return $c
}
function Label($x,$y,$w,$caption) { [void](Control Label $x $y $w 26 $caption) }
function Combo($x,$y,$w) {
    $combo = Control ComboBox $x $y $w 30 ''
    $combo.DropDownStyle = 'DropDownList'
    return $combo
}
function Table($x,$y,$w,$h,$columns) {
    $v = Control ListView $x $y $w $h ''
    $v.View = 'Details'
    $v.FullRowSelect = $true
    $v.GridLines = $true
    foreach ($col in $columns) { [void]$v.Columns.Add($col[0], $col[1]) }
    return $v
}
function Rows($table,$records) {
    $table.Items.Clear()
    foreach ($record in $records) {
        $cells = $record -split ' \| '
        $row = New-Object Windows.Forms.ListViewItem($cells[0])
        foreach ($cell in $cells[1..($cells.Count-1)]) { [void]$row.SubItems.Add($cell) }
        [void]$table.Items.Add($row)
    }
}
$heading = Control Label 20 13 620 37 'Отгрузка оптового заказа'
$heading.Font = New-Object Drawing.Font('Segoe UI',18,[Drawing.FontStyle]::Bold)
Label 22 55 800 'Учебная дата — 27.11.2026. Каждый запуск открывает новый склад с исходными остатками.'
Label 22 92 200 'Заказ покупателя'
$orders = Combo 22 119 492
$preview = Control Button 524 116 153 34 'Показать план'
$ship = Control Button 685 116 151 34 'Отгрузить'
Label 22 166 540 'Партии на складе'
$receive = Control Button 651 155 185 34 'Пополнить склад…'
$stock = Table 22 194 815 135 @(('Код',65),('Товар',228),('Партия',95),('Годна до',150),('Остаток, кор.',165))
Label 22 343 805 'Результат по заказу'
$result = Control TextBox 22 370 815 91 ''
$result.Multiline = $true
$result.ReadOnly = $true
$result.ScrollBars = 'Vertical'
Label 22 478 805 'Создать свой заказ'
Label 22 510 255 'Покупатель'
Label 310 510 164 'Печенье, кор.'
Label 493 510 170 'Мармелад, кор.'
$buyer = Combo 22 538 267
[void]$buyer.Items.Add('Магазин «К чаю»')
[void]$buyer.Items.Add('Кофейня «Сахар»')
$buyer.SelectedIndex = 0
$cookies = Control NumericUpDown 310 538 145 28 ''
$candy = Control NumericUpDown 493 538 145 28 ''
foreach ($quantity in @($cookies,$candy)) { $quantity.Maximum = 100000 }
$cookies.Value = 10
$create = Control Button 660 535 176 34 'Создать заказ'
Label 22 590 812 'Для первого опыта выберите заказ № 1. Заказ № 2 показывает отказ при нехватке товара.'
function Reload([int]$selected) {
    $orderLines = ((Store @('orders')) -split '\r?\n' | Select-Object -Skip 1)
    $info = [ordered]@{}
    foreach ($line in $orderLines) {
        $id,$customer,$state,$product,$qty = $line -split ' \| '
        if (!$info.Contains($id)) {
            $status = if ($state -eq 'OPEN') { 'открыт' } else { 'отгружен' }
            $info[$id] = "№ $id · $customer · $status ·"
        }
        $info[$id] += " $product × $qty"
    }
    $orders.Items.Clear()
    foreach ($id in $info.Keys) {
        $index = $orders.Items.Add($info[$id])
        if ([int]$id -eq $selected) { $orders.SelectedIndex = $index }
    }
    Rows $stock ((Store @('stock')) -split '\r?\n' | Select-Object -Skip 1)
}
function Action($name) {
    try {
        $id = ([string]$orders.SelectedItem -split ' ')[1]
        $output = Store @($name,$id,'--date','2026-11-27')
        if ($name -eq 'ship') { Reload ([int]$id) }
        $result.Text = ($output -split '\r?\n') -join [Environment]::NewLine
    } catch { $result.Text = $_.Exception.Message }
}
$orders.Add_SelectedIndexChanged({$result.Clear()})
$preview.Add_Click({Action 'plan'})
$ship.Add_Click({Action 'ship'})
$create.Add_Click({
    try {
        $lines = @()
        if ($cookies.Value) { $lines += '1=' + $cookies.Value }
        if ($candy.Value) { $lines += '2=' + $candy.Value }
        if (!$lines.Count) { throw 'Добавьте хотя бы одну коробку.' }
        $reply = Store (@('new',[string]($buyer.SelectedIndex+1)) + $lines)
        Reload ([int](($reply -split ' ')[-1]))
        $result.Text = $reply
    } catch { $result.Text = $_.Exception.Message }
})
$receive.Add_Click({
    $dialog = New-Object Windows.Forms.Form
    $dialog.Text = 'Приёмка новой партии'
    $dialog.Font = $form.Font
    $dialog.ClientSize = New-Object Drawing.Size(380,265)
    $dialog.FormBorderStyle = 'FixedDialog'
    $dialog.StartPosition = 'CenterParent'
    $dialog.MaximizeBox = $false
    $dialog.MinimizeBox = $false
    function Field($kind,$x,$y,$w,$h,$caption) {
        $c = New-Object ("Windows.Forms." + $kind)
        $c.SetBounds($x,$y,$w,$h)
        $c.Text = $caption
        $dialog.Controls.Add($c)
        return $c
    }
    try {
        $null = Field Label 18 15 340 23 'Товар'
        $goods = Field ComboBox 18 42 340 30 ''
        $goods.DropDownStyle = 'DropDownList'
        $goods.Items.AddRange(@('Печенье овсяное','Мармелад ягодный'))
        $goods.SelectedIndex = 0
        $null = Field Label 18 85 145 24 'Коробок'
        $null = Field Label 188 85 170 24 'Годна до'
        $count = Field NumericUpDown 18 114 145 30 ''
        $count.Minimum = 1
        $count.Maximum = 100000
        $expiry = Field DateTimePicker 188 114 170 30 ''
        $expiry.Format = 'Short'
        $expiry.MinDate = [datetime]::new(2026,11,27)
        $expiry.Value = [datetime]::new(2026,12,20)
        $null = Field Label 18 160 340 32 'Номер новой партии присвоится автоматически.'
        $ok = Field Button 18 207 185 35 'Принять партию'
        $cancel = Field Button 224 207 134 35 'Отмена'
        $ok.DialogResult = 'OK'
        $cancel.DialogResult = 'Cancel'
        $dialog.AcceptButton = $ok
        $dialog.CancelButton = $cancel
        if ($SelfTest) {
            $dialog.Add_Shown({$count.Value = 11; $ok.PerformClick()})
        }
        if ($dialog.ShowDialog($form) -eq 'OK') {
            $selected = ([string]$orders.SelectedItem -split ' ')[1]
            $reply = Store @('receive',[string]($goods.SelectedIndex + 1),[string]$count.Value,$expiry.Value.ToString('yyyy-MM-dd'))
            Reload ([int]$selected)
            $result.Text = $reply
        }
    } catch { $result.Text = $_.Exception.Message }
    finally { $dialog.Dispose() }
})
try {
    if (!$ExistingDb) { $null = Store @('init') }
    Reload $OrderId
    if ($SelfTest) {
        $form.Show()
        $preview.PerformClick()
        if ($result.Text -notmatch '101 \| 20') { throw "Preview: $($result.Text)" }
        $orders.SelectedIndex = 1
        $ship.PerformClick()
        if ($result.Text -notmatch 'не хватает 5') { throw "Shortage: $($result.Text)" }
        $orders.SelectedIndex = 0
        $ship.PerformClick()
        if ($stock.Items[2].SubItems[4].Text -ne '15') { throw "Shipment: $($result.Text)" }
        $ship.PerformClick()
        if ($result.Text -notmatch 'Уже отгружен') { throw 'Repeated shipment' }
        $create.PerformClick()
        if ($result.Text -notmatch 'Создан заказ 4') { throw "Create: $($result.Text)" }
        $cookies.Value = 26
        $create.PerformClick()
        $ship.PerformClick()
        if ($result.Text -notmatch 'не хватает 11') { throw 'Expected shortage of 11' }
        $receive.PerformClick()
        if ($result.Text -notmatch 'Принята партия') { throw "Receipt: $($result.Text)" }
        $ship.PerformClick()
        if ($result.Text -notmatch 'Отгружен' -or $result.Text -notmatch '202 \| 11') { throw "Retry: $($result.Text)" }
        'PASS: preview, shortage, shipment, repeat, order entry, receive 11 boxes and retry'
    } else { [void]$form.ShowDialog() }
} catch {
    if ($SelfTest) { throw }
    [void][Windows.Forms.MessageBox]::Show($_.Exception.Message,'Ошибка запуска')
} finally { $form.Dispose() }