param(
    [Parameter(Mandatory = $true)]
    [string]$CapturePath,
    [Parameter(Mandatory = $true)]
    [string]$FrameMarker
)

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$script:mouseSeen = $false
$form = New-Object System.Windows.Forms.Form
$form.Text = "Office integration input sink - $FrameMarker"
$form.StartPosition = 'CenterScreen'
$form.Width = 900
$form.Height = 600
$form.TopMost = $true

$label = New-Object System.Windows.Forms.Label
$label.Dock = 'Top'
$label.Height = 55
$label.Font = New-Object System.Drawing.Font('Segoe UI', 16)
$label.Text = "Frame marker: $FrameMarker. Click below and type from the controller."

$textBox = New-Object System.Windows.Forms.TextBox
$textBox.Dock = 'Fill'
$textBox.Multiline = $true
$textBox.ScrollBars = 'Vertical'
$textBox.Font = New-Object System.Drawing.Font('Consolas', 24)

$form.Controls.Add($textBox)
$form.Controls.Add($label)

function Save-InputState {
    $content = "mouse=$script:mouseSeen`ntext=$($textBox.Text)"
    [System.IO.File]::WriteAllText($CapturePath, $content)
}

$textBox.add_TextChanged({ Save-InputState })
$textBox.add_MouseDown({
    $script:mouseSeen = $true
    Save-InputState
})
$form.add_Shown({
    $textBox.Focus()
    Save-InputState
})

[System.Windows.Forms.Application]::Run($form)
