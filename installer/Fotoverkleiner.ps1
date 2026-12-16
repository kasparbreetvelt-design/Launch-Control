# Fotoverkleiner App v1.4 - Windows PowerShell 5.1 / .NET Framework.
# Separate Windows app; no Chrome folder permissions needed.
param([string]$LaunchUri = '')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$script:chosenFolder = ''
$script:isProcessing = $false
$script:stopRequested = $false
$script:previewFiles = @()
$script:subfolderFallback = $false
$script:scannedSubfolders = 0
$script:jpegCodec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' } | Select-Object -First 1

$form = New-Object System.Windows.Forms.Form
$form.Text = 'Fotoverkleiner v1.4 TEST'
$form.StartPosition = 'CenterScreen'
$form.Size = [System.Drawing.Size]::new(870, 610)
$form.MinimumSize = [System.Drawing.Size]::new(760, 540)
$form.Font = [System.Drawing.Font]::new('Segoe UI', 10)
$form.BackColor = [System.Drawing.Color]::FromArgb(248,249,251)
$form.ForeColor = [System.Drawing.Color]::FromArgb(29,38,49)

$heading = New-Object System.Windows.Forms.Label
$heading.Text = 'Foto''s verkleinen'
$heading.Font = [System.Drawing.Font]::new('Segoe UI Semibold', 19, [System.Drawing.FontStyle]::Bold)
$heading.Location = [System.Drawing.Point]::new(24, 19)
$heading.Size = [System.Drawing.Size]::new(760, 42)
$form.Controls.Add($heading)

$intro = New-Object System.Windows.Forms.Label
$intro.Text = 'Kies een map. Als daar geen foto''s staan, doorzoeken we submappen. Originelen bewaren we per map in Origineel.'
$intro.Location = [System.Drawing.Point]::new(26, 68)
$intro.Size = [System.Drawing.Size]::new(800, 44)
$intro.Anchor = 'Top,Left,Right'
$form.Controls.Add($intro)

$folderLabel = New-Object System.Windows.Forms.Label
$folderLabel.Text = 'Map met foto''s'
$folderLabel.Location = [System.Drawing.Point]::new(26, 119)
$folderLabel.Size = [System.Drawing.Size]::new(160, 24)
$form.Controls.Add($folderLabel)

$pathText = New-Object System.Windows.Forms.TextBox
$pathText.Location = [System.Drawing.Point]::new(26, 146)
$pathText.Size = [System.Drawing.Size]::new(505, 30)
$pathText.ReadOnly = $true
$pathText.Anchor = 'Top,Left,Right'
$form.Controls.Add($pathText)

$chooseButton = New-Object System.Windows.Forms.Button
$chooseButton.Text = 'Map kiezen...'
$chooseButton.Location = [System.Drawing.Point]::new(545, 144)
$chooseButton.Size = [System.Drawing.Size]::new(130, 34)
$chooseButton.Anchor = 'Top,Right'
$form.Controls.Add($chooseButton)

$openFolderButton = New-Object System.Windows.Forms.Button
$openFolderButton.Text = 'Open map'
$openFolderButton.Location = [System.Drawing.Point]::new(682, 144)
$openFolderButton.Size = [System.Drawing.Size]::new(134, 34)
$openFolderButton.Anchor = 'Top,Right'
$openFolderButton.Enabled = $false
$form.Controls.Add($openFolderButton)

$sizeLabel = New-Object System.Windows.Forms.Label
$sizeLabel.Text = 'Maximale lange zijde'
$sizeLabel.Location = [System.Drawing.Point]::new(26, 194)
$sizeLabel.Size = [System.Drawing.Size]::new(185, 24)
$form.Controls.Add($sizeLabel)
$pixelSize = New-Object System.Windows.Forms.NumericUpDown
$pixelSize.Location = [System.Drawing.Point]::new(214, 192)
$pixelSize.Size = [System.Drawing.Size]::new(113, 28)
$pixelSize.Minimum = 300
$pixelSize.Maximum = 6000
$pixelSize.Increment = 100
$pixelSize.Value = 2200
$form.Controls.Add($pixelSize)
$pixelUnit = New-Object System.Windows.Forms.Label
$pixelUnit.Text = 'pixels'
$pixelUnit.Location = [System.Drawing.Point]::new(335, 194)
$pixelUnit.Size = [System.Drawing.Size]::new(70, 24)
$form.Controls.Add($pixelUnit)

$targetLabel = New-Object System.Windows.Forms.Label
$targetLabel.Text = 'Richtgrootte'
$targetLabel.Location = [System.Drawing.Point]::new(455, 194)
$targetLabel.Size = [System.Drawing.Size]::new(125, 24)
$form.Controls.Add($targetLabel)
$targetSize = New-Object System.Windows.Forms.NumericUpDown
$targetSize.Location = [System.Drawing.Point]::new(585, 192)
$targetSize.Size = [System.Drawing.Size]::new(110, 28)
$targetSize.Minimum = 100
$targetSize.Maximum = 5000
$targetSize.Increment = 100
$targetSize.Value = 800
$form.Controls.Add($targetSize)
$targetUnit = New-Object System.Windows.Forms.Label
$targetUnit.Text = 'KB (streefwaarde)'
$targetUnit.Location = [System.Drawing.Point]::new(700, 194)
$targetUnit.Size = [System.Drawing.Size]::new(145, 24)
$form.Controls.Add($targetUnit)

$info = New-Object System.Windows.Forms.Label
$info.Text = 'JPG, JPEG, PNG. Alleen bij lege hoofdmap: submappen. Mappen Origineel worden overgeslagen.'
$info.Location = [System.Drawing.Point]::new(26, 229)
$info.Size = [System.Drawing.Size]::new(800, 27)
$info.Anchor = 'Top,Left,Right'
$form.Controls.Add($info)

$filesTitle = New-Object System.Windows.Forms.Label
$filesTitle.Text = 'Nog geen map gekozen'
$filesTitle.Location = [System.Drawing.Point]::new(26, 269)
$filesTitle.Size = [System.Drawing.Size]::new(785, 26)
$filesTitle.Anchor = 'Top,Left,Right'
$filesTitle.Font = [System.Drawing.Font]::new('Segoe UI', 10, [System.Drawing.FontStyle]::Bold)
$form.Controls.Add($filesTitle)

$log = New-Object System.Windows.Forms.ListBox
$log.Location = [System.Drawing.Point]::new(26, 299)
$log.Size = [System.Drawing.Size]::new(790, 169)
$log.Anchor = 'Top,Left,Right,Bottom'
$log.HorizontalScrollbar = $true
$form.Controls.Add($log)

$progress = New-Object System.Windows.Forms.ProgressBar
$progress.Location = [System.Drawing.Point]::new(26, 482)
$progress.Size = [System.Drawing.Size]::new(790, 20)
$progress.Anchor = 'Bottom,Left,Right'
$form.Controls.Add($progress)

$status = New-Object System.Windows.Forms.Label
$status.Text = 'Gereed om een map te kiezen.'
$status.Location = [System.Drawing.Point]::new(26, 512)
$status.Size = [System.Drawing.Size]::new(530, 28)
$status.Anchor = 'Bottom,Left,Right'
$form.Controls.Add($status)

$startButton = New-Object System.Windows.Forms.Button
$startButton.Text = 'Foto''s verkleinen'
$startButton.Location = [System.Drawing.Point]::new(567, 512)
$startButton.Size = [System.Drawing.Size]::new(160, 34)
$startButton.Anchor = 'Bottom,Right'
$startButton.Enabled = $false
$startButton.BackColor = [System.Drawing.Color]::FromArgb(240,183,44)
$startButton.FlatStyle = 'Flat'
$form.Controls.Add($startButton)

$stopButton = New-Object System.Windows.Forms.Button
$stopButton.Text = 'Sluiten'
$stopButton.Location = [System.Drawing.Point]::new(737, 512)
$stopButton.Size = [System.Drawing.Size]::new(79, 34)
$stopButton.Anchor = 'Bottom,Right'
$stopButton.Enabled = $true
$form.Controls.Add($stopButton)

function Add-LogLine([string]$line) {
  [void]$log.Items.Add($line)
  $log.TopIndex = $log.Items.Count - 1
}
function Get-Photos([string]$folder) {
  # BELANGRIJK: niet recursief zoeken wanneer hoofdmap al foto's heeft.
  # Volg nooit symlinks/junctions en scan geen map met de naam Origineel.
  $script:subfolderFallback = $false
  $script:scannedSubfolders = 0
  if ([System.IO.Path]::GetFileName($folder.TrimEnd('\')) -ieq 'Origineel') {
    Add-LogLine 'De map Origineel is een back-upmap en wordt niet verwerkt.'
    return @()
  }
  $direct = @(Get-ChildItem -LiteralPath $folder -File -ErrorAction Stop |
    Where-Object { $_.Extension -match '^\.(jpg|jpeg|png)$' -and -not ($_.Attributes -band [System.IO.FileAttributes]::ReparsePoint) } |
    Sort-Object FullName)
  if ($direct.Count -gt 0) { return @($direct) }

  $script:subfolderFallback = $true
  $gevonden = New-Object 'System.Collections.Generic.List[System.IO.FileInfo]'
  $wachtrij = New-Object 'System.Collections.Generic.Queue[string]'
  $wachtrij.Enqueue($folder)
  while ($wachtrij.Count -gt 0) {
    $nu = $wachtrij.Dequeue()
    try {
      $submappen = @(Get-ChildItem -LiteralPath $nu -Directory -ErrorAction Stop |
        Where-Object { $_.Name -ine 'Origineel' -and -not ($_.Attributes -band [System.IO.FileAttributes]::ReparsePoint) } |
        Sort-Object FullName)
    } catch {
      Add-LogLine ('Submappen niet leesbaar: ' + $nu + ' - ' + $_.Exception.Message)
      continue
    }
    foreach ($submap in $submappen) {
      $script:scannedSubfolders++
      try {
        $fotos = @(Get-ChildItem -LiteralPath $submap.FullName -File -ErrorAction Stop |
          Where-Object { $_.Extension -match '^\.(jpg|jpeg|png)$' -and -not ($_.Attributes -band [System.IO.FileAttributes]::ReparsePoint) })
        foreach ($foto in $fotos) { [void]$gevonden.Add($foto) }
      } catch {
        Add-LogLine ('Foto''s niet leesbaar: ' + $submap.FullName + ' - ' + $_.Exception.Message)
      }
      $wachtrij.Enqueue($submap.FullName)
    }
  }
  return @($gevonden.ToArray() | Sort-Object FullName)
}
function Refresh-PhotoList {
  $script:previewFiles = @()
  if (-not $script:chosenFolder) { return }
  try {
    $script:previewFiles = @(Get-Photos $script:chosenFolder)
    $plek = if ($script:subfolderFallback) {
      ('in {0} onderzochte submap(pen)' -f $script:scannedSubfolders)
    } else { 'in de gekozen hoofdmap' }
    $filesTitle.Text = ('Gevonden: {0} foto(s) {1}' -f $script:previewFiles.Count, $plek)
    $startButton.Enabled = ($script:previewFiles.Count -gt 0)
    $status.Text = if ($script:previewFiles.Count -gt 0) { 'Klaar om te verkleinen.' } else { 'Geen te verwerken foto''s aangetroffen.' }
    Add-LogLine ("Map geselecteerd: " + $script:chosenFolder)
    Add-LogLine ($filesTitle.Text)
  } catch {
    $filesTitle.Text = 'Map kan niet gelezen worden'
    $status.Text = $_.Exception.Message
    $startButton.Enabled = $false
    Add-LogLine ('FOUT: ' + $_.Exception.Message)
  }
}
function Apply-PhotoOrientation([System.Drawing.Image]$img) {
  try {
    if ($img.PropertyIdList -contains 274) {
      $value = [int]$img.GetPropertyItem(274).Value[0]
      switch ($value) {
        2 { $img.RotateFlip([System.Drawing.RotateFlipType]::RotateNoneFlipX) }
        3 { $img.RotateFlip([System.Drawing.RotateFlipType]::Rotate180FlipNone) }
        4 { $img.RotateFlip([System.Drawing.RotateFlipType]::Rotate180FlipX) }
        5 { $img.RotateFlip([System.Drawing.RotateFlipType]::Rotate90FlipX) }
        6 { $img.RotateFlip([System.Drawing.RotateFlipType]::Rotate90FlipNone) }
        7 { $img.RotateFlip([System.Drawing.RotateFlipType]::Rotate270FlipX) }
        8 { $img.RotateFlip([System.Drawing.RotateFlipType]::Rotate270FlipNone) }
      }
    }
  } catch { Add-LogLine ('EXIF-orientatie niet gelezen: ' + $_.Exception.Message) }
}
function Convert-OnePhoto([System.IO.FileInfo]$file, [int]$maxPixels, [long]$maxBytes) {
  $originalFolder = Join-Path $file.DirectoryName 'Origineel'
  $backup = Join-Path $originalFolder $file.Name
  $base = [System.IO.Path]::GetFileNameWithoutExtension($file.Name)
  $outName = if ($file.Extension -ieq '.jpg') { $file.Name } else { $base + '.jpg' }
  $output = Join-Path $file.DirectoryName $outName
  if ([System.IO.File]::Exists($backup)) { return ('OVERGESLAGEN (origineel bestaat): ' + $file.Name) }
  if (($output -ine $file.FullName) -and [System.IO.File]::Exists($output)) { return ('OVERGESLAGEN (uitvoer bestaat): ' + $outName) }
  $tmp = Join-Path $file.DirectoryName ('.foto_tmp_' + [guid]::NewGuid().ToString('N') + '.jpg')
  $img = $null; $bmp = $null; $graphics = $null
  try {
    $img = [System.Drawing.Image]::FromFile($file.FullName)
    Apply-PhotoOrientation $img
    $scale = [Math]::Min(1.0, ([double]$maxPixels / [Math]::Max($img.Width, $img.Height)))
    $w = [Math]::Max(1, [int][Math]::Round($img.Width * $scale))
    $h = [Math]::Max(1, [int][Math]::Round($img.Height * $scale))
    $bmp = New-Object System.Drawing.Bitmap($w, $h)
    $graphics = [System.Drawing.Graphics]::FromImage($bmp)
    $graphics.Clear([System.Drawing.Color]::White)
    $graphics.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::HighQuality
    $graphics.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $graphics.DrawImage($img, 0, 0, $w, $h)
    $graphics.Dispose(); $graphics = $null
    $img.Dispose(); $img = $null
    $actualQuality = 40
    foreach ($quality in @(86, 78, 70, 62, 54, 46, 40)) {
      if ([System.IO.File]::Exists($tmp)) { [System.IO.File]::Delete($tmp) }
      $parameters = New-Object System.Drawing.Imaging.EncoderParameters(1)
      $parameters.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter([System.Drawing.Imaging.Encoder]::Quality, [long]$quality)
      try { $bmp.Save($tmp, $script:jpegCodec, $parameters) }
      finally { $parameters.Dispose() }
      $actualQuality = $quality
      if ((Get-Item -LiteralPath $tmp).Length -le $maxBytes) { break }
    }
    $bmp.Dispose(); $bmp = $null
    $check = [System.Drawing.Image]::FromFile($tmp)
    try { if ($check.Width -le 0 -or $check.Height -le 0) { throw 'Ongeldige uitvoer.' } }
    finally { $check.Dispose() }
    $newSize = (Get-Item -LiteralPath $tmp).Length
    if ($newSize -le 0) { throw 'Leeg uitvoerbestand.' }
    if (-not (Test-Path -LiteralPath $originalFolder -PathType Container)) {
      [void](New-Item -ItemType Directory -Path $originalFolder -Force -ErrorAction Stop)
    }
    # Do not move the source until output has been saved and verified.
    [System.IO.File]::Move($file.FullName, $backup)
    try { [System.IO.File]::Move($tmp, $output) }
    catch {
      if (-not [System.IO.File]::Exists($file.FullName)) { [System.IO.File]::Move($backup, $file.FullName) }
      throw
    }
    $sizeKB = [Math]::Round($newSize / 1024)
    $limitText = if ($newSize -gt $maxBytes) { ' (boven streefwaarde)' } else { '' }
    return ("OK: {0} -> {1} ({2} KB, q={3}){4}" -f $file.Name, $outName, $sizeKB, $actualQuality, $limitText)
  } finally {
    if ($graphics) { $graphics.Dispose() }
    if ($bmp) { $bmp.Dispose() }
    if ($img) { $img.Dispose() }
    if ([System.IO.File]::Exists($tmp)) { [System.IO.File]::Delete($tmp) }
  }
}

$chooseButton.Add_Click({
  if ($script:isProcessing) { return }
  $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
  $dialog.Description = 'Kies de map met foto''s'
  $dialog.ShowNewFolderButton = $false
  if ($script:chosenFolder -and [System.IO.Directory]::Exists($script:chosenFolder)) {
    $dialog.SelectedPath = $script:chosenFolder
  }
  if ($dialog.ShowDialog($form) -eq [System.Windows.Forms.DialogResult]::OK) {
    $script:chosenFolder = $dialog.SelectedPath
    $pathText.Text = $script:chosenFolder
    $openFolderButton.Enabled = $true
    $form.Text = 'Fotoverkleiner v1.4 TEST'
    $log.Items.Clear()
    Refresh-PhotoList
  }
  $dialog.Dispose()
})
$openFolderButton.Add_Click({
  if (-not $script:chosenFolder -or -not [System.IO.Directory]::Exists($script:chosenFolder)) { return }
  try {
    [void][System.Diagnostics.Process]::Start('explorer.exe', ('"' + $script:chosenFolder + '"'))
  } catch {
    [void][System.Windows.Forms.MessageBox]::Show($form, $_.Exception.Message, 'Map openen mislukt')
  }
})
$stopButton.Add_Click({
  if ($script:isProcessing) {
    $script:stopRequested = $true
    $status.Text = 'Stop aangevraagd; huidige foto wordt afgemaakt.'
    $stopButton.Enabled = $false
    return
  }
  # Buiten een verwerking is dit een echte Sluiten-knop.
  $form.Close()
})
$startButton.Add_Click({
  if ($script:isProcessing -or -not $script:chosenFolder -or $script:previewFiles.Count -eq 0) { return }
  $response = [System.Windows.Forms.MessageBox]::Show(
    $form,
    ("{0} foto(s) verwerken?`n`nOriginele foto's gaan PER BRONMAP naar de submap 'Origineel'.`nNieuwe JPG's blijven in dezelfde bronmap.`nBestaande bestanden worden nooit overschreven.`n`nEr gebeurt niets totdat je op JA klikt." -f $script:previewFiles.Count),
    'Bevestigen - Fotoverkleiner',
    [System.Windows.Forms.MessageBoxButtons]::YesNo,
    [System.Windows.Forms.MessageBoxIcon]::Question)
  if ($response -ne [System.Windows.Forms.DialogResult]::Yes) { return }
  $script:isProcessing = $true
  $script:stopRequested = $false
  $startButton.Enabled = $false
  $chooseButton.Enabled = $false
  $openFolderButton.Enabled = $false
  $pixelSize.Enabled = $false
  $targetSize.Enabled = $false
  $stopButton.Text = 'Stop'
  $stopButton.Enabled = $true
  $status.ForeColor = [System.Drawing.Color]::FromArgb(29,38,49)
  $progress.Minimum = 0
  $progress.Maximum = [Math]::Max(1, $script:previewFiles.Count)
  $progress.Value = 0
  $countOk = 0; $countSkip = 0; $countFailed = 0; $done = 0
  $fatalMessage = ''
  $completionMessage = ''
  $pixels = [int]$pixelSize.Value
  $maxBytes = [long]$targetSize.Value * 1024
  try {
    foreach ($file in @($script:previewFiles)) {
      if ($script:stopRequested) { break }
      $status.Text = ("Bezig: {0} ({1}/{2})" -f $file.Name, ($done + 1), $script:previewFiles.Count)
      $form.Refresh()
      [System.Windows.Forms.Application]::DoEvents()
      try {
        $result = Convert-OnePhoto $file $pixels $maxBytes
        Add-LogLine $result
        if ($result.StartsWith('OK:')) { $countOk++ } else { $countSkip++ }
      } catch {
        $countFailed++
        Add-LogLine ('FOUT ' + $file.Name + ': ' + $_.Exception.Message)
      }
      $done++
      $progress.Value = [Math]::Min($progress.Maximum, $done)
      [System.Windows.Forms.Application]::DoEvents()
    }
  } catch {
    $fatalMessage = $_.Exception.Message
    $countFailed++
    Add-LogLine ('FOUT tijdens verwerken: ' + $fatalMessage)
  } finally {
    $script:isProcessing = $false
    $stopButton.Text = 'Sluiten'
    $stopButton.Enabled = $true
    $chooseButton.Enabled = $true
    $openFolderButton.Enabled = $true
    $pixelSize.Enabled = $true
    $targetSize.Enabled = $true
    # Refresh-PhotoList overschrijft de status: daarom pas DAARNA de eindmelding zetten.
    Refresh-PhotoList
    if ($script:stopRequested) {
      $completionMessage = ("Gestopt - {0} verwerkt, {1} overgeslagen, {2} fouten." -f $countOk,$countSkip,$countFailed)
    } elseif ($countFailed -gt 0) {
      $completionMessage = ("Klaar met fouten - {0} verwerkt, {1} overgeslagen, {2} fouten." -f $countOk,$countSkip,$countFailed)
    } else {
      $completionMessage = ("KLAAR - {0} verwerkt, {1} overgeslagen, 0 fouten." -f $countOk,$countSkip)
    }
    $status.Text = $completionMessage
    $form.Text = 'Fotoverkleiner v1.4 TEST - ' + $completionMessage
    $status.ForeColor = if ($countFailed -gt 0 -or $script:stopRequested) {
      [System.Drawing.Color]::FromArgb(153,85,10)
    } else {
      [System.Drawing.Color]::FromArgb(20,122,65)
    }
    $filesTitle.Text = $completionMessage
    Add-LogLine ('--- ' + $completionMessage + ' ---')
  }

  # Zichtbaar ook als het venster niet actief is: meldvenster met OK en een werkende Sluiten-knop erachter.
  if ($script:stopRequested) {
    $finishTitle = 'Fotoverkleiner - Gestopt'
    $finishIcon = [System.Windows.Forms.MessageBoxIcon]::Warning
  } elseif ($countFailed -gt 0) {
    $finishTitle = 'Fotoverkleiner - Afgerond met fouten'
    $finishIcon = [System.Windows.Forms.MessageBoxIcon]::Warning
  } else {
    $finishTitle = 'Fotoverkleiner - Klaar!'
    $finishIcon = [System.Windows.Forms.MessageBoxIcon]::Information
  }
  $finishText = ("{0}`n`nVerkleind: {1}`nOvergeslagen: {2}`nFouten: {3}`n`nNieuwe JPG's: in de bronmap van elke foto`nOriginelen: in 'Origineel' per bronmap`n`nKlik op OK. Daarna kun je de map openen of op Sluiten klikken." -f $completionMessage,$countOk,$countSkip,$countFailed)
  if ($fatalMessage) { $finishText += ("`n`nFout: " + $fatalMessage) }
  [void][System.Windows.Forms.MessageBox]::Show($form, $finishText, $finishTitle, [System.Windows.Forms.MessageBoxButtons]::OK, $finishIcon)
})
$form.Add_FormClosing({
  param($sender, $eventArgs)
  if ($script:isProcessing) {
    $eventArgs.Cancel = $true
    [void][System.Windows.Forms.MessageBox]::Show('Verwerking bezig. Klik op Stop en sluit na afloop.', 'Fotoverkleiner')
  }
})
[void][System.Windows.Forms.Application]::Run($form)
