param(
    [string]$Root = "",
    [switch]$Install,
    [switch]$CheckOnly,
    [switch]$Download,
    [switch]$SkipPython,
    [string]$LogFile = ""
)

$ErrorActionPreference = "Stop"
$script:LogFile = $LogFile
if ($script:LogFile) {
    $logParent = Split-Path -Parent $script:LogFile
    if ($logParent -and -not (Test-Path -LiteralPath $logParent)) {
        New-Item -ItemType Directory -Path $logParent -Force | Out-Null
    }
}

function Write-UiLog {
    param([string]$Message, [string]$Tag = "信息")
    $line = "[$Tag] $Message"
    if ($script:LogFile) {
        Add-Content -LiteralPath $script:LogFile -Value $line -Encoding UTF8
    } else {
        Write-Host $line
    }
}

function Set-PrimaryButtonStyle {
    param($Button)
    $Button.FlatStyle = "Flat"
    $Button.UseVisualStyleBackColor = $false
    $Button.BackColor = [System.Drawing.Color]::FromArgb(37, 99, 235)
    $Button.ForeColor = [System.Drawing.Color]::White
    $Button.FlatAppearance.BorderSize = 0
    $Button.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(29, 78, 216)
    $Button.FlatAppearance.MouseDownBackColor = [System.Drawing.Color]::FromArgb(30, 64, 175)
    $Button.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 9.5, [System.Drawing.FontStyle]::Bold)
}

function Get-ModelSpecs {
    @(
        [pscustomobject]@{
            Name = "LTX-2.3 BF16 主模型"
            Rel = "checkpoints\ltx-2.3-22b-dev.safetensors"
            OfficialUrl = "https://huggingface.co/Lightricks/LTX-2.3/resolve/main/ltx-2.3-22b-dev.safetensors"
            Url = "https://hf-mirror.com/Lightricks/LTX-2.3/resolve/main/ltx-2.3-22b-dev.safetensors"
            Size = [int64]46149344974
            Gated = $false
        },
        [pscustomobject]@{
            Name = "LTX-2.3 蒸馏加速 LoRA"
            Rel = "loras\ltx-2.3-22b-distilled-lora-384-1.1.safetensors"
            OfficialUrl = "https://huggingface.co/Lightricks/LTX-2.3/resolve/main/ltx-2.3-22b-distilled-lora-384-1.1.safetensors"
            Url = "https://hf-mirror.com/Lightricks/LTX-2.3/resolve/main/ltx-2.3-22b-distilled-lora-384-1.1.safetensors"
            Size = [int64]7605507256
            Gated = $false
        },
        [pscustomobject]@{
            Name = "LTX-2.3 局部重绘 IC-LoRA"
            Rel = "loras\ltx-2.3-22b-ic-lora-in-outpainting-0.9.safetensors"
            OfficialUrl = "https://huggingface.co/Lightricks/LTX-2.3-22b-IC-LoRA-In-Outpainting/resolve/main/ltx-2.3-22b-ic-lora-in-outpainting-0.9.safetensors"
            Url = "https://hf-mirror.com/Lightricks/LTX-2.3-22b-IC-LoRA-In-Outpainting/resolve/main/ltx-2.3-22b-ic-lora-in-outpainting-0.9.safetensors"
            Size = [int64]1308778338
            Gated = $true
        },
        [pscustomobject]@{
            Name = "Gemma 3 12B BF16 文本编码器"
            Rel = "text_encoders\gemma_3_12B_it.safetensors"
            OfficialUrl = "https://huggingface.co/Comfy-Org/ltx-2/resolve/main/split_files/text_encoders/gemma_3_12B_it.safetensors"
            Url = "https://hf-mirror.com/Comfy-Org/ltx-2/resolve/main/split_files/text_encoders/gemma_3_12B_it.safetensors"
            Size = [int64]24379468890
            Gated = $false
        }
    )
}

function Get-InstallContext {
    param([string]$SelectedPath)

    if ([string]::IsNullOrWhiteSpace($SelectedPath)) {
        throw "请先选择 ComfyUI 安装目录。"
    }
    $text = $SelectedPath.Trim().Trim('"')
    if (-not [IO.Path]::IsPathRooted($text)) {
        $text = Join-Path (Get-Location).Path $text
    }
    try {
        $full = [IO.Path]::GetFullPath($text)
    } catch {
        throw "所选目录不是有效的文件夹路径。"
    }
    $full = $full.TrimEnd([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)
    if (-not (Test-Path -LiteralPath $full -PathType Container)) {
        throw "所选目录不存在。"
    }

    $portablePy = Join-Path $full "python_embeded\python.exe"
    $portableComfy = Join-Path $full "ComfyUI"
    if ((Test-Path -LiteralPath $portablePy -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Path $portableComfy "main.py") -PathType Leaf)) {
        return [pscustomobject]@{
            Layout = "ComfyUI 便携版"
            SelectedRoot = $full
            ComfyRoot = $portableComfy
            Python = $portablePy
            ComfyRel = "ComfyUI"
            PythonRel = "python_embeded\python.exe"
            NodesRel = "ComfyUI\custom_nodes"
            ModelsRel = "ComfyUI\models"
            Nodes = Join-Path $portableComfy "custom_nodes"
            Models = Join-Path $portableComfy "models"
        }
    }

    if ((Test-Path -LiteralPath (Join-Path $full "main.py") -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Path $full "custom_nodes") -PathType Container)) {
        $candidates = @(
            [pscustomobject]@{ Rel = ".venv\Scripts\python.exe"; Path = (Join-Path $full ".venv\Scripts\python.exe") },
            [pscustomobject]@{ Rel = "..\python_embeded\python.exe"; Path = (Join-Path $full "..\python_embeded\python.exe") },
            [pscustomobject]@{ Rel = "..\standalone-env\python.exe"; Path = (Join-Path $full "..\standalone-env\python.exe") }
        )
        $python = $null
        foreach ($candidate in $candidates) {
            if (Test-Path -LiteralPath $candidate.Path -PathType Leaf) {
                $python = $candidate
                break
            }
        }
        if (-not $python) {
            throw "目录看起来是 ComfyUI，但没有找到可用的 Python：`n  .venv\Scripts\python.exe`n  ..\python_embeded\python.exe`n  ..\standalone-env\python.exe"
        }
        return [pscustomobject]@{
            Layout = "ComfyUI 目录"
            SelectedRoot = $full
            ComfyRoot = $full
            Python = $python.Path
            ComfyRel = "."
            PythonRel = $python.Rel
            NodesRel = "custom_nodes"
            ModelsRel = "models"
            Nodes = Join-Path $full "custom_nodes"
            Models = Join-Path $full "models"
        }
    }

    throw "没有识别到 ComfyUI 安装结构。请选择包含下列相对路径的目录：`n  python_embeded\python.exe`n  ComfyUI\main.py`n或直接选择含 main.py、custom_nodes 的 ComfyUI 目录。"
}

function Get-ModelStates {
    param($Context)
    $states = @()
    foreach ($spec in Get-ModelSpecs) {
        $dst = Join-Path $Context.Models $spec.Rel
        $part = $dst + ".part"
        $state = "缺失"
        $actual = [int64]0
        if (Test-Path -LiteralPath $dst -PathType Leaf) {
            $actual = (Get-Item -LiteralPath $dst).Length
            if ($actual -eq $spec.Size) {
                $state = "完整"
            } else {
                $state = "不完整"
            }
        } elseif (Test-Path -LiteralPath $part -PathType Leaf) {
            $state = "待续传"
            $actual = (Get-Item -LiteralPath $part).Length
        }
        $states += [pscustomobject]@{
            Spec = $spec
            Path = $dst
            PartPath = $part
            Relative = "$($Context.ModelsRel)\$($spec.Rel)"
            State = $state
            Actual = $actual
        }
    }
    return $states
}

function Get-PackageVersion {
    param([string]$Folder)
    $versionFile = Join-Path $Folder "VERSION"
    if (Test-Path -LiteralPath $versionFile -PathType Leaf) {
        return (Get-Content -LiteralPath $versionFile -Raw).Trim()
    }
    return ""
}

function Expand-NodeZip {
    param([string]$ZipPath, [string]$Destination)
    New-Item -ItemType Directory -Path $Destination -Force | Out-Null
    $tar = Get-Command tar.exe -ErrorAction SilentlyContinue
    if ($tar) {
        & $tar.Source -xf $ZipPath -C $Destination
        if ($LASTEXITCODE -ne 0) {
            throw "解压 $([IO.Path]::GetFileName($ZipPath)) 失败。"
        }
        return
    }
    try {
        Expand-Archive -LiteralPath $ZipPath -DestinationPath $Destination -Force
    } catch {
        throw "解压 $([IO.Path]::GetFileName($ZipPath)) 失败。请确认压缩包完整。"
    }
}

function Install-NodePackage {
    param($Context, [string]$Name)

    $target = Join-Path $Context.Nodes $Name
    $targetRel = "$($Context.NodesRel)\$Name"
    $zip = Join-Path $PSScriptRoot "$Name.zip"
    $targetOk = Test-Path -LiteralPath (Join-Path $target "__init__.py") -PathType Leaf
    $existing = Test-Path -LiteralPath $target -PathType Container

    if ($existing -and $targetOk -and $Name -ne "ComfyUI-VideoRemoval") {
        Write-UiLog "节点 $targetRel 已存在，保留现有版本。" "跳过"
        return
    }
    if (-not (Test-Path -LiteralPath $zip -PathType Leaf)) {
        if ($existing -and $targetOk) {
            Write-UiLog "节点 $targetRel 已安装；同目录未找到 $Name.zip，跳过更新。" "跳过"
            return
        }
        throw "找不到节点包 $Name.zip。请把安装脚本和节点包放在同一个文件夹。"
    }

    $stage = Join-Path $Context.ComfyRoot ("_installer_staging_" + [guid]::NewGuid().ToString("N"))
    try {
        Expand-NodeZip -ZipPath $zip -Destination $stage
        $extracted = Join-Path $stage $Name
        if (-not (Test-Path -LiteralPath (Join-Path $extracted "__init__.py") -PathType Leaf)) {
            throw "$Name.zip 的目录结构不正确，应为 $Name\__init__.py。"
        }

        $newVersion = Get-PackageVersion $extracted
        if ($existing -and $targetOk) {
            $oldVersion = Get-PackageVersion $target
            if ($Name -eq "ComfyUI-VideoRemoval" -and $oldVersion -and $newVersion -and ($oldVersion -eq $newVersion)) {
                Write-UiLog "节点 $targetRel 已是最新版本（$newVersion）。" "跳过"
                return
            }
        }

        if ($existing) {
            $backupRoot = Join-Path $Context.ComfyRoot "_installer_backups"
            $backupName = $Name + "_" + (Get-Date -Format "yyyyMMdd_HHmmss")
            $backup = Join-Path $backupRoot $backupName
            New-Item -ItemType Directory -Path $backupRoot -Force | Out-Null
            Move-Item -LiteralPath $target -Destination $backup
            Write-UiLog "已备份旧节点到 $($Context.ComfyRel)\_installer_backups\$backupName。" "备份"
        }

        try {
            New-Item -ItemType Directory -Path $Context.Nodes -Force | Out-Null
            Move-Item -LiteralPath $extracted -Destination $target
        } catch {
            if ($backup -and (Test-Path -LiteralPath $backup) -and -not (Test-Path -LiteralPath $target)) {
                Move-Item -LiteralPath $backup -Destination $target
            }
            throw "部署节点 $targetRel 失败，已尝试恢复旧版本。"
        }

        if ($existing) {
            $suffix = if ($newVersion) { "（$newVersion）" } else { "" }
            Write-UiLog "节点 $targetRel 已更新$suffix。" "完成"
        } else {
            $suffix = if ($newVersion) { "（$newVersion）" } else { "" }
            Write-UiLog "节点 $targetRel 已部署$suffix。" "完成"
        }
    } finally {
        if (Test-Path -LiteralPath $stage) {
            Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

function Install-Nodes {
    param($Context)
    Write-UiLog "部署自定义节点到 $($Context.NodesRel) ..."
    Install-NodePackage -Context $Context -Name "ComfyUI-VideoRemoval"
    Install-NodePackage -Context $Context -Name "ComfyUI-LTXVideo"
}

function Invoke-Pip {
    param($Context, [string[]]$Arguments, [string]$What)
    Write-UiLog $What
    $mirror = "https://pypi.tuna.tsinghua.edu.cn/simple"
    & $Context.Python -m pip @Arguments --disable-pip-version-check --prefer-binary -i $mirror 2>&1 |
        ForEach-Object { Write-UiLog $_.ToString() "pip" }
    if ($LASTEXITCODE -ne 0) {
        throw "pip 安装失败：$What。请查看上方 [pip] 日志和网络。"
    }
}

function Test-PythonDependencies {
    param($Context)
    $probe = @"
import importlib.util, sys
mods = ['colour', 'diffusers', 'einops', 'huggingface_hub', 'kornia', 'ninja', 'OpenImageIO', 'transformers', 'cv2', 'imageio_ffmpeg', 'av']
missing = [m for m in mods if importlib.util.find_spec(m) is None]
if missing:
    print('MISSING_MODULES=' + ','.join(missing))
    sys.exit(1)
print('ALL_REQUIRED_MODULES_FOUND')
try:
    import av, imageio_ffmpeg, os
    from av.codec.codec import codecs_available
    encoders = [c for c in ['libx264', 'aac'] if c not in codecs_available]
    ffmpeg_ok = os.path.isfile(imageio_ffmpeg.get_ffmpeg_exe())
    if encoders or not ffmpeg_ok:
        print('VIDEO_CONVERT_MISSING=' + ','.join(encoders + ([] if ffmpeg_ok else ['ffmpeg'])))
        sys.exit(2)
    print('VIDEO_CONVERT_READY=libx264,aac,ffmpeg')
except Exception as exc:
    print('VIDEO_CONVERT_CHECK_FAILED=' + str(exc))
    sys.exit(2)
"@
    $output = & $Context.Python -c $probe 2>&1
    $code = $LASTEXITCODE
    foreach ($line in $output) { Write-UiLog $line.ToString() "检查" }
    return ($code -eq 0)
}

function Install-Python {
    param($Context)

    & $Context.Python -m pip --version *> $null
    if ($LASTEXITCODE -ne 0) {
        throw "ComfyUI 自带的 Python 中没有可用的 pip（$($Context.PythonRel)）。"
    }
    Write-UiLog "使用 ComfyUI 自带的 Python：$($Context.PythonRel)" "信息"

    $requirements = Join-Path $Context.Nodes "ComfyUI-LTXVideo\requirements.txt"
    $requirementsRel = "$($Context.NodesRel)\ComfyUI-LTXVideo\requirements.txt"
    if (-not (Test-Path -LiteralPath $requirements -PathType Leaf)) {
        throw "找不到 $requirementsRel。请先让节点部署成功。"
    }

    Invoke-Pip -Context $Context -Arguments @("install", "-r", $requirements) -What "安装 ComfyUI-LTXVideo 的 requirements.txt ..."
    Invoke-Pip -Context $Context -Arguments @("install", "opencv-python", "imageio-ffmpeg", "av") -What "安装视频转码依赖：PyAV（av）、imageio-ffmpeg、opencv-python ..."

    if (-not (Test-PythonDependencies $Context)) {
        throw "Python 依赖或视频转码组件不完整，请查看上方 [检查] 和 [pip] 日志。"
    }
}

function Install-Models {
    param($Context)
    $downloader = Join-Path $PSScriptRoot "ModelDownloader.py"
    if (-not (Test-Path -LiteralPath $downloader -PathType Leaf)) {
        throw "缺少 ModelDownloader.py，请将它与首次运行脚本放在同一个文件夹。"
    }
    $missing = @(Get-ModelStates $Context | Where-Object { $_.State -ne "完整" })
    if ($missing.Count -eq 0) {
        Write-UiLog "所有模型文件均已完整存在。" "跳过"
        return
    }
    $manifest = Join-Path ([IO.Path]::GetTempPath()) ("VideoRemovalModels_" + [guid]::NewGuid().ToString("N") + ".json")
    $items = @($missing | ForEach-Object {
        [ordered]@{
            name = $_.Spec.Name
            official_url = $_.Spec.OfficialUrl
            mirror_url = $_.Spec.Url
            size = $_.Spec.Size
            dest = $_.Path
            gated = $_.Spec.Gated
        }
    })
    [IO.File]::WriteAllText($manifest, ($items | ConvertTo-Json -Depth 5), [Text.UTF8Encoding]::new($false))
    $oldConsole = $null
    $oldPython = $env:PYTHONIOENCODING
    try {
        try { $oldConsole = [Console]::OutputEncoding } catch { }
        try { [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false) } catch { }
        $OutputEncoding = [Text.UTF8Encoding]::new($false)
        $env:PYTHONIOENCODING = "utf-8"
        & $Context.Python -X utf8 -u $downloader --manifest $manifest 2>&1 | ForEach-Object {
            Write-UiLog $_.ToString() "下载"
        }
        $code = $LASTEXITCODE
    } finally {
        if ($oldConsole) {
            try { [Console]::OutputEncoding = $oldConsole } catch { }
        }
        $env:PYTHONIOENCODING = $oldPython
        Remove-Item -LiteralPath $manifest -Force -ErrorAction SilentlyContinue
    }
    if ($code -ne 0) {
        if ($missing | Where-Object { $_.Spec.Gated }) {
            Write-UiLog "受限模型需要先在 Hugging Face 同意许可并配置 HF_TOKEN，或使用手动下载。" "提示"
        }
        throw "模型自动下载未完成。已下载的部分仍保存在 .part 文件，重新点击自动下载会继续。"
    }
    $remaining = @(Get-ModelStates $Context | Where-Object { $_.State -ne "完整" })
    if ($remaining.Count -gt 0) {
        throw "模型文件校验未通过，请重新运行自动下载。"
    }
}

function Write-ModelDownloadInfo {
    param($Item)
    Write-UiLog "  官方下载地址：$($Item.Spec.OfficialUrl)" "地址"
    Write-UiLog "  镜像下载地址：$($Item.Spec.Url)" "地址"
    Write-UiLog "  存放位置（相对所选安装目录）：$($Item.Relative)" "位置"
}

function Write-ManualModelGuide {
    param($Context)
    Write-UiLog "以下模型未集齐，请手动下载并放到指定位置：" "提示"
    foreach ($item in (Get-ModelStates $Context)) {
        if ($item.State -ne "完整") {
            Write-UiLog "模型：$($item.Spec.Name)（$($item.State)）" "缺失"
            Write-ModelDownloadInfo $item
        }
    }
}

function Show-DownloadChoiceDialog {
    param($Owner, [object[]]$Missing)
    $totalSize = [int64](($Missing | ForEach-Object { $_.Spec.Size } | Measure-Object -Sum).Sum)
    $totalGb = ([double]$totalSize / 1GB).ToString("0.0")
    $dialog = New-Object System.Windows.Forms.Form
    $dialog.Text = "下载模型"
    $dialog.ClientSize = New-Object System.Drawing.Size(500, 232)
    $dialog.FormBorderStyle = "FixedDialog"
    $dialog.MaximizeBox = $false
    $dialog.MinimizeBox = $false
    $dialog.StartPosition = "CenterParent"
    $dialog.BackColor = [System.Drawing.Color]::FromArgb(245, 247, 250)
    $dialog.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 9.5)

    $heading = New-Object System.Windows.Forms.Label
    $heading.Text = "发现模型缺失"
    $heading.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 12, [System.Drawing.FontStyle]::Bold)
    $heading.Location = New-Object System.Drawing.Point(22, 18)
    $heading.AutoSize = $true
    $dialog.Controls.Add($heading)

    $summary = New-Object System.Windows.Forms.Label
    $summary.Text = "缺少 $($Missing.Count) 个模型，共约 $totalGb GB。请选择下载方式："
    $summary.Location = New-Object System.Drawing.Point(24, 54)
    $summary.AutoSize = $true
    $dialog.Controls.Add($summary)

    $details = New-Object System.Windows.Forms.Label
    $details.Text = "自动下载：自动测速选择官方或镜像线路，多线程并支持断点续传。`n手动下载：查看下载地址和存放位置，可复制、可点击。"
    $details.ForeColor = [System.Drawing.Color]::FromArgb(71, 85, 105)
    $details.Location = New-Object System.Drawing.Point(24, 86)
    $details.Size = New-Object System.Drawing.Size(452, 50)
    $dialog.Controls.Add($details)

    $script:DownloadChoice = "cancel"
    $btnAuto = New-Object System.Windows.Forms.Button
    $btnAuto.Text = "自动下载"
    $btnAuto.Size = New-Object System.Drawing.Size(150, 36)
    $btnAuto.Location = New-Object System.Drawing.Point(24, 168)
    Set-PrimaryButtonStyle $btnAuto
    $btnAuto.Add_Click({ $script:DownloadChoice = "auto"; $dialog.Close() })
    $dialog.Controls.Add($btnAuto)

    $btnManual = New-Object System.Windows.Forms.Button
    $btnManual.Text = "手动下载"
    $btnManual.Size = New-Object System.Drawing.Size(150, 36)
    $btnManual.Location = New-Object System.Drawing.Point(186, 168)
    Set-PrimaryButtonStyle $btnManual
    $btnManual.Add_Click({ $script:DownloadChoice = "manual"; $dialog.Close() })
    $dialog.Controls.Add($btnManual)

    $btnCancel = New-Object System.Windows.Forms.Button
    $btnCancel.Text = "取消"
    $btnCancel.Size = New-Object System.Drawing.Size(100, 36)
    $btnCancel.Location = New-Object System.Drawing.Point(348, 168)
    $btnCancel.Add_Click({ $dialog.Close() })
    $dialog.Controls.Add($btnCancel)
    $dialog.CancelButton = $btnCancel

    $dialog.ShowDialog($Owner) | Out-Null
    $dialog.Dispose()
    return $script:DownloadChoice
}

function Show-ManualDownloadDialog {
    param($Owner, [object[]]$Missing)
    $dialog = New-Object System.Windows.Forms.Form
    $dialog.Text = "手动下载模型"
    $panelHeight = [Math]::Min(390, [Math]::Max(116, $Missing.Count * 92 + 18))
    $buttonsY = 104 + $panelHeight + 16
    $dialogHeight = $buttonsY + 36 + 20
    $dialog.ClientSize = New-Object System.Drawing.Size(780, $dialogHeight)
    $dialog.MinimumSize = New-Object System.Drawing.Size(700, 300)
    $dialog.StartPosition = "CenterParent"
    $dialog.BackColor = [System.Drawing.Color]::FromArgb(245, 247, 250)
    $dialog.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 9.5)

    $header = New-Object System.Windows.Forms.Panel
    $header.Dock = "Top"
    $header.Height = 56
    $header.BackColor = [System.Drawing.Color]::FromArgb(31, 41, 55)
    $dialog.Controls.Add($header)

    $heading = New-Object System.Windows.Forms.Label
    $heading.Text = "手动下载模型"
    $heading.ForeColor = [System.Drawing.Color]::White
    $heading.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 13, [System.Drawing.FontStyle]::Bold)
    $heading.AutoSize = $true
    $heading.Location = New-Object System.Drawing.Point(22, 14)
    $header.Controls.Add($heading)

    $intro = New-Object System.Windows.Forms.Label
    $intro.Text = "点击线路后在浏览器下载，并把文件保存到对应位置；完成后重启 ComfyUI。"
    $intro.ForeColor = [System.Drawing.Color]::FromArgb(71, 85, 105)
    $intro.AutoSize = $true
    $intro.Location = New-Object System.Drawing.Point(22, 72)
    $dialog.Controls.Add($intro)

    $panel = New-Object System.Windows.Forms.Panel
    $panel.Location = New-Object System.Drawing.Point(22, 104)
    $panel.Size = New-Object System.Drawing.Size(736, $panelHeight)
    $panel.Anchor = "Top,Bottom,Left,Right"
    $panel.AutoScroll = $true
    $panel.BackColor = [System.Drawing.Color]::FromArgb(17, 24, 39)
    $dialog.Controls.Add($panel)

    $linkColor = [System.Drawing.Color]::FromArgb(186, 230, 253)
    $y = 14
    for ($index = 0; $index -lt $Missing.Count; $index++) {
        $item = $Missing[$index]
        $nameLabel = New-Object System.Windows.Forms.Label
        $nameLabel.Text = "$($index + 1). $($item.Spec.Name)"
        $nameLabel.ForeColor = [System.Drawing.Color]::White
        $nameLabel.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 9.5, [System.Drawing.FontStyle]::Bold)
        $nameLabel.AutoSize = $true
        $nameLabel.Location = New-Object System.Drawing.Point(14, $y)
        $panel.Controls.Add($nameLabel)

        $pathBox = New-Object System.Windows.Forms.TextBox
        $pathBox.Text = "保存到：$($item.Relative)"
        $pathBox.ReadOnly = $true
        $pathBox.BorderStyle = "FixedSingle"
        $pathBox.BackColor = [System.Drawing.Color]::FromArgb(31, 41, 55)
        $pathBox.ForeColor = [System.Drawing.Color]::FromArgb(226, 232, 240)
        $pathBox.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 9)
        $pathBoxY = $y + 26
        $pathBox.Location = New-Object System.Drawing.Point(30, $pathBoxY)
        $pathBox.Size = New-Object System.Drawing.Size(684, 26)
        $pathBox.Anchor = "Top,Left,Right"
        $panel.Controls.Add($pathBox)

        $rows = New-Object System.Windows.Forms.FlowLayoutPanel
        $rowsY = $y + 56
        $rows.Location = New-Object System.Drawing.Point(27, $rowsY)
        $rows.Size = New-Object System.Drawing.Size(684, 26)
        $rows.FlowDirection = "LeftToRight"
        $rows.WrapContents = $false
        $rows.BackColor = [System.Drawing.Color]::FromArgb(17, 24, 39)
        $panel.Controls.Add($rows)

        $hint = New-Object System.Windows.Forms.Label
        $hint.Text = "下载线路："
        $hint.ForeColor = [System.Drawing.Color]::FromArgb(203, 213, 225)
        $hint.AutoSize = $true
        $hint.Margin = New-Object System.Windows.Forms.Padding(3, 5, 3, 0)
        $rows.Controls.Add($hint)

        foreach ($pair in @(@("官方线路", $item.Spec.OfficialUrl), @("镜像线路", $item.Spec.Url))) {
            $link = New-Object System.Windows.Forms.LinkLabel
            $link.Text = $pair[0]
            $link.Tag = $pair[1]
            $link.AutoSize = $true
            $link.LinkColor = $linkColor
            $link.ActiveLinkColor = [System.Drawing.Color]::White
            $link.VisitedLinkColor = $linkColor
            $link.LinkBehavior = "AlwaysUnderline"
            $link.Margin = New-Object System.Windows.Forms.Padding(8, 5, 8, 0)
            $link.Links.Add(0, $link.Text.Length)
            $link.Add_LinkClicked({ param($sender, $e) try { Start-Process "$($sender.Tag)" } catch { } })
            $rows.Controls.Add($link)
        }
        $y += 92
    }

    $copyHint = New-Object System.Windows.Forms.Label
    $copyHint.Text = "地址和保存位置可复制"
    $copyHint.ForeColor = [System.Drawing.Color]::FromArgb(71, 85, 105)
    $copyHint.AutoSize = $true
    $copyHintY = $buttonsY + 10
    $copyHint.Location = New-Object System.Drawing.Point(24, $copyHintY)
    $copyHint.Anchor = "Bottom,Left"
    $dialog.Controls.Add($copyHint)

    $btnCopy = New-Object System.Windows.Forms.Button
    $btnCopy.Text = "复制全部下载信息"
    $btnCopy.Size = New-Object System.Drawing.Size(176, 36)
    $btnCopy.Location = New-Object System.Drawing.Point(486, $buttonsY)
    $btnCopy.Anchor = "Bottom,Right"
    Set-PrimaryButtonStyle $btnCopy
    $btnCopy.Add_Click({
        $lines = New-Object System.Collections.Generic.List[string]
        $lines.Add("请手动下载以下模型：")
        $lines.Add("")
        for ($i = 0; $i -lt $Missing.Count; $i++) {
            $item = $Missing[$i]
            $lines.Add("$($i + 1). $($item.Spec.Name)")
            $lines.Add("保存到：$($item.Relative)")
            $lines.Add("官方：$($item.Spec.OfficialUrl)")
            $lines.Add("镜像：$($item.Spec.Url)")
            if ($i -lt $Missing.Count - 1) { $lines.Add("") }
        }
        try {
            [System.Windows.Forms.Clipboard]::SetText(($lines -join "`r`n"))
            $copyHint.Text = "已复制到剪贴板"
        } catch {
            $copyHint.Text = "复制失败，请选中文字后按 Ctrl+C"
        }
    })
    $dialog.Controls.Add($btnCopy)

    $btnClose = New-Object System.Windows.Forms.Button
    $btnClose.Text = "关闭"
    $btnClose.Size = New-Object System.Drawing.Size(90, 36)
    $btnClose.Location = New-Object System.Drawing.Point(674, $buttonsY)
    $btnClose.Anchor = "Bottom,Right"
    $btnClose.Add_Click({ $dialog.Close() })
    $dialog.Controls.Add($btnClose)
    $dialog.CancelButton = $btnClose

    $dialog.ShowDialog($Owner) | Out-Null
    $dialog.Dispose()
}

function Invoke-Check {
    param($Context)
    $script:CheckDepsFailed = $false
    $script:CheckModelsFailed = $false
    Write-UiLog "开始检查自定义节点、Python 依赖和模型（不修改文件、不下载模型）。"

    $videoTarget = Join-Path $Context.Nodes "ComfyUI-VideoRemoval"
    if (Test-Path -LiteralPath (Join-Path $videoTarget "__init__.py") -PathType Leaf) {
        $v = Get-PackageVersion $videoTarget
        if ($v) {
            Write-UiLog "ComfyUI-VideoRemoval 已安装（版本 $v）。" "就绪"
            if ($v -ne "1.8.0") {
                Write-UiLog "ComfyUI-VideoRemoval 版本较旧，缺少最新功能，请点击「安装依赖」。"
                $script:CheckDepsFailed = $true
            }
        } else {
            Write-UiLog "ComfyUI-VideoRemoval 已安装，但版本较旧，请点击「安装依赖」更新。"
            $script:CheckDepsFailed = $true
        }
    } else {
        Write-UiLog "缺少 $($Context.NodesRel)\ComfyUI-VideoRemoval。" "缺失"
        $script:CheckDepsFailed = $true
    }

    $ltxTarget = Join-Path $Context.Nodes "ComfyUI-LTXVideo"
    if (Test-Path -LiteralPath (Join-Path $ltxTarget "__init__.py") -PathType Leaf) {
        Write-UiLog "ComfyUI-LTXVideo 已安装。" "就绪"
    } else {
        Write-UiLog "缺少 $($Context.NodesRel)\ComfyUI-LTXVideo。" "缺失"
        $script:CheckDepsFailed = $true
    }

    if (-not (Test-PythonDependencies $Context)) {
        Write-UiLog "Python 依赖或视频转码组件不完整。" "缺失"
        $script:CheckDepsFailed = $true
    }

    foreach ($item in (Get-ModelStates $Context)) {
        if ($item.State -eq "完整") {
            Write-UiLog "模型 $($item.Relative) 已就绪。" "就绪"
        } else {
            Write-UiLog "模型 $($item.Spec.Name) 状态：$($item.State)。" "缺失"
            Write-ModelDownloadInfo $item
            $script:CheckModelsFailed = $true
        }
    }

    if (-not (Get-Command curl.exe -ErrorAction SilentlyContinue)) {
        Write-UiLog "未找到 curl.exe，仅影响首次运行可选的自动下载；按日志地址手动下载不受影响。" "提示"
    }

    if ($script:CheckDepsFailed) {
        Write-UiLog "自定义节点或 Python 依赖有缺失，请点击「安装依赖」补齐。" "未完成"
        return $false
    }
    if ($script:CheckModelsFailed) {
        Write-UiLog "依赖和自定义节点已就绪；模型未集齐，请按上方地址手动下载。" "未完成"
        return $false
    }
    Write-UiLog "检查通过：自定义节点、Python 依赖和模型均已就绪。" "完成"
    return $true
}

function Invoke-Worker {
    try {
        $ctx = Get-InstallContext -SelectedPath $Root
        Write-UiLog "已识别：$($ctx.Layout)。以下路径均相对所选安装目录。"
        Write-UiLog "ComfyUI 目录：$($ctx.ComfyRel)"

        if ($CheckOnly) {
            if (Invoke-Check $ctx) { exit 0 }
            if ($script:CheckDepsFailed) { exit 10 }
            exit 11
        }

        if ($Download) {
            Write-UiLog "开始自动下载缺失模型。"
            Install-Models $ctx
            Write-UiLog "模型已全部下载并校验完成。请关闭并重新启动 ComfyUI。" "完成"
            exit 0
        }

        if ($Install) {
            Write-UiLog "开始部署 LTX-2.3 视频局部重绘工作流依赖。"
            Install-Nodes $ctx
            if ($SkipPython) {
                Write-UiLog "已跳过 Python 依赖安装。" "跳过"
            } else {
                Install-Python $ctx
            }
            Write-UiLog "自定义节点和 Python 依赖已就绪。"
            $remaining = @(Get-ModelStates $ctx | Where-Object { $_.State -ne "完整" })
            if ($remaining.Count -gt 0) {
                Write-UiLog "还有 $($remaining.Count) 个模型缺失，点击「下载模型」继续。"
                exit 11
            }
            Write-UiLog "请关闭并重新启动 ComfyUI。" "完成"
            exit 0
        }
    } catch {
        Write-UiLog $_.Exception.Message "失败"
        exit 1
    }
}

function Show-InstallerWindow {
    # 隐藏 PowerShell 控制台窗口（只隐藏控制台，不影响 WinForms 窗口）
    try {
        if (-not ("ConsoleUtil.Win32" -as [type])) {
            Add-Type -Namespace ConsoleUtil -Name Win32 -MemberDefinition @'
[DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
'@
        }
        $hwnd = [ConsoleUtil.Win32]::GetConsoleWindow()
        if ($hwnd -ne [IntPtr]::Zero) {
            [ConsoleUtil.Win32]::ShowWindow($hwnd, 0) | Out-Null
        }
    } catch {
        # 隐藏控制台失败不影响主界面
    }

    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    [System.Windows.Forms.Application]::EnableVisualStyles()

    $form = New-Object System.Windows.Forms.Form
    $form.Text = "视频局部重绘 - 首次运行"
    $form.ClientSize = New-Object System.Drawing.Size(840, 640)
    $form.MinimumSize = New-Object System.Drawing.Size(780, 580)
    $form.StartPosition = "CenterScreen"
    $form.BackColor = [System.Drawing.Color]::FromArgb(245, 247, 250)
    $form.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 9.5)

    $header = New-Object System.Windows.Forms.Panel
    $header.Dock = "Top"
    $header.Height = 78
    $header.BackColor = [System.Drawing.Color]::FromArgb(31, 41, 55)
    $form.Controls.Add($header)

    $title = New-Object System.Windows.Forms.Label
    $title.Text = "视频局部重绘 · LTX-2.3 首次运行"
    $title.AutoSize = $true
    $title.ForeColor = [System.Drawing.Color]::White
    $title.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 15, [System.Drawing.FontStyle]::Bold)
    $title.Location = New-Object System.Drawing.Point(22, 14)
    $header.Controls.Add($title)

    $subtitle = New-Object System.Windows.Forms.Label
    $subtitle.Text = "检查节点、Python 依赖和模型；缺什么补什么，脚本留在当前文件夹即可。"
    $subtitle.AutoSize = $true
    $subtitle.ForeColor = [System.Drawing.Color]::FromArgb(203, 213, 225)
    $subtitle.Location = New-Object System.Drawing.Point(24, 48)
    $header.Controls.Add($subtitle)

    $dirLabel = New-Object System.Windows.Forms.Label
    $dirLabel.Text = "ComfyUI 安装目录（其下应有 python_embeded 和 ComfyUI 两个子文件夹）"
    $dirLabel.AutoSize = $true
    $dirLabel.Location = New-Object System.Drawing.Point(22, 94)
    $form.Controls.Add($dirLabel)

    $pathBox = New-Object System.Windows.Forms.TextBox
    $pathBox.Location = New-Object System.Drawing.Point(22, 120)
    $pathBox.Size = New-Object System.Drawing.Size(680, 28)
    $pathBox.Anchor = "Top,Left,Right"
    $form.Controls.Add($pathBox)

    $browse = New-Object System.Windows.Forms.Button
    $browse.Text = "选择目录..."
    $browse.Location = New-Object System.Drawing.Point(712, 118)
    $browse.Size = New-Object System.Drawing.Size(106, 30)
    $browse.Anchor = "Top,Right"
    Set-PrimaryButtonStyle $browse
    $form.Controls.Add($browse)

    $hint = New-Object System.Windows.Forms.Label
    $hint.Text = "脚本留在当前文件夹即可，无需复制到安装目录；日志中的目标位置统一使用相对路径。"
    $hint.ForeColor = [System.Drawing.Color]::FromArgb(71, 85, 105)
    $hint.AutoSize = $true
    $hint.Location = New-Object System.Drawing.Point(22, 154)
    $form.Controls.Add($hint)

    $status = New-Object System.Windows.Forms.Label
    $status.Text = "请选择 ComfyUI 安装目录。"
    $status.AutoEllipsis = $true
    $status.ForeColor = [System.Drawing.Color]::FromArgb(30, 64, 175)
    $status.Location = New-Object System.Drawing.Point(22, 180)
    $status.Size = New-Object System.Drawing.Size(796, 24)
    $status.Anchor = "Top,Left,Right"
    $form.Controls.Add($status)

    $logBox = New-Object System.Windows.Forms.RichTextBox
    $logBox.Location = New-Object System.Drawing.Point(22, 210)
    $logBox.Size = New-Object System.Drawing.Size(796, 328)
    $logBox.Anchor = "Top,Bottom,Left,Right"
    $logBox.Multiline = $true
    $logBox.ReadOnly = $true
    $logBox.ScrollBars = "Both"
    $logBox.WordWrap = $false
    $logBox.DetectUrls = $false
    $logBox.BackColor = [System.Drawing.Color]::FromArgb(17, 24, 39)
    $logBox.ForeColor = [System.Drawing.Color]::FromArgb(229, 231, 235)
    $logBox.Font = New-Object System.Drawing.Font("Microsoft YaHei UI", 9.5)
    $logLinkColor = [System.Drawing.Color]::FromArgb(186, 230, 253)
    $logLinkFont = New-Object System.Drawing.Font($logBox.Font, [System.Drawing.FontStyle]::Underline)
    $script:LogLinks = @()
    $form.Controls.Add($logBox)

    $progress = New-Object System.Windows.Forms.ProgressBar
    $progress.Location = New-Object System.Drawing.Point(22, 548)
    $progress.Size = New-Object System.Drawing.Size(796, 16)
    $progress.Anchor = "Bottom,Left,Right"
    $progress.Style = "Marquee"
    $progress.Visible = $false
    $form.Controls.Add($progress)

    $btnInstall = New-Object System.Windows.Forms.Button
    $btnInstall.Text = "检查依赖"
    $btnInstall.Size = New-Object System.Drawing.Size(140, 34)
    $btnInstall.Location = New-Object System.Drawing.Point(568, 578)
    $btnInstall.Anchor = "Bottom,Right"
    Set-PrimaryButtonStyle $btnInstall
    $form.Controls.Add($btnInstall)

    $btnClose = New-Object System.Windows.Forms.Button
    $btnClose.Text = "关闭"
    $btnClose.Size = New-Object System.Drawing.Size(90, 34)
    $btnClose.Location = New-Object System.Drawing.Point(728, 578)
    $btnClose.Anchor = "Bottom,Right"
    $form.Controls.Add($btnClose)

    $form.AcceptButton = $btnInstall
    $form.CancelButton = $btnClose

    $script:Worker = $null
    $script:WorkerMode = ""
    $script:WorkerLog = ""
    $script:LogShownLength = 0
    $script:PrimaryAction = "check"
    $script:Timer = New-Object System.Windows.Forms.Timer
    $script:Timer.Interval = 200

    function Set-PrimaryAction {
        param([string]$Action)
        $script:PrimaryAction = $Action
        if ($Action -eq "install") {
            $btnInstall.Text = "安装依赖"
        } elseif ($Action -eq "download") {
            $btnInstall.Text = "下载模型"
        } else {
            $btnInstall.Text = "检查依赖"
        }
    }

    function Set-LogHyperlinkColor {
        $script:LogLinks = @()
        $text = $logBox.Text
        if (-not $text) { return }
        $matches = [regex]::Matches($text, 'https?://[^\s\r\n]+')
        if ($matches.Count -eq 0) { return }
        $script:LogLinks = @($matches | ForEach-Object {
            [pscustomobject]@{ Start = $_.Index; Length = $_.Length; Url = $_.Value }
        })
        $savedStart = $logBox.SelectionStart
        $savedLength = $logBox.SelectionLength
        try {
            foreach ($match in $script:LogLinks) {
                $logBox.Select($match.Start, $match.Length)
                $logBox.SelectionColor = $logLinkColor
                $logBox.SelectionFont = $logLinkFont
            }
        } catch {
            # 控件销毁期间忽略链接重着色失败
        } finally {
            $logBox.Select($savedStart, $savedLength)
        }
    }

    function Get-LogLinkAt {
        param([int]$X, [int]$Y)
        if (-not $script:LogLinks -or $script:LogLinks.Count -eq 0) { return $null }
        $point = New-Object System.Drawing.Point($X, $Y)
        $index = $logBox.GetCharIndexFromPosition($point)
        $charPos = $logBox.GetPositionFromCharIndex($index)
        if ($Y -lt $charPos.Y -or $Y -ge ($charPos.Y + $logBox.Font.Height + 2)) { return $null }
        foreach ($link in $script:LogLinks) {
            if ($index -ge $link.Start -and $index -lt ($link.Start + $link.Length)) { return $link }
        }
        return $null
    }

    function Append-ColoredLogLine {
        param([string]$Text, [System.Drawing.Color]$Color)
        $prefix = ""
        if ($logBox.TextLength -gt 0 -and -not $logBox.Text.EndsWith("`n")) {
            $prefix = "`r`n"
        }
        $logBox.SelectionStart = $logBox.TextLength
        $logBox.SelectionLength = 0
        $logBox.SelectionColor = $Color
        $logBox.SelectionFont = $logBox.Font
        $logBox.AppendText($prefix + $Text + "`r`n")
        $logBox.SelectionColor = $logBox.ForeColor
        $logBox.SelectionFont = $logBox.Font
        $logBox.SelectionStart = $logBox.TextLength
        Set-LogHyperlinkColor
        try {
            $logBox.ScrollToCaret()
        } catch {
            # 某些控件状态下滚动会返回 E_FAIL，不影响日志内容
        }
    }

    function Read-WorkerLog {
        if (-not $script:WorkerLog -or -not (Test-Path -LiteralPath $script:WorkerLog -PathType Leaf)) {
            return
        }
        try {
            $text = [IO.File]::ReadAllText($script:WorkerLog, [Text.Encoding]::UTF8)
        } catch {
            return
        }
        if ($text.Length -ne $script:LogShownLength) {
            $script:LogShownLength = $text.Length
            $logBox.Text = $text
            Set-LogHyperlinkColor
            $logBox.SelectionStart = $logBox.TextLength
            $logBox.SelectionColor = $logBox.ForeColor
            $logBox.SelectionFont = $logBox.Font
            try {
                $logBox.ScrollToCaret()
            } catch {
                # 控件尚未就绪或已销毁时忽略滚动失败
            }
        }
    }

    function Set-Busy {
        param([bool]$Busy)
        $btnInstall.Enabled = -not $Busy
        $browse.Enabled = -not $Busy
        $pathBox.Enabled = -not $Busy
        $progress.Visible = $Busy
    }

    function Update-DirectoryStatus {
        $isCheck = $script:PrimaryAction -eq "check"
        if (-not $pathBox.Text.Trim()) {
            if ($isCheck) { $status.Text = "请选择 ComfyUI 安装目录。" }
            return
        }
        try {
            $ctx = Get-InstallContext -SelectedPath $pathBox.Text
            if ($isCheck) { $status.Text = "已识别：$($ctx.Layout)；将部署到 $($ctx.NodesRel)" }
        } catch {
            if ($isCheck) { $status.Text = "目录结构未识别，请重新选择。" }
        }
    }

    $browse.Add_Click({
        $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
        $dialog.Description = "选择 ComfyUI 安装目录（包含 python_embeded 和 ComfyUI 子文件夹）"
        $dialog.ShowNewFolderButton = $false
        if ($pathBox.Text.Trim() -and (Test-Path -LiteralPath $pathBox.Text.Trim())) {
            $dialog.SelectedPath = $pathBox.Text.Trim()
        }
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            $pathBox.Text = $dialog.SelectedPath
            Update-DirectoryStatus
        }
    })

    $pathBox.Add_Leave({ Update-DirectoryStatus })
    $pathBox.Add_TextChanged({
        Set-PrimaryAction "check"
        Update-DirectoryStatus
    })

    $finishHandler = {
        param([int]$Code)
        $mode = $script:WorkerMode
        try { $script:Worker.WaitForExit(1500) | Out-Null } catch { }
        Read-WorkerLog
        $script:Timer.Stop()
        $script:Worker = $null
        if ($script:WorkerLog -and (Test-Path -LiteralPath $script:WorkerLog)) {
            Remove-Item -LiteralPath $script:WorkerLog -Force -ErrorAction SilentlyContinue
        }
        Set-Busy $false
        if ($mode -eq "check") {
            if ($Code -eq 0) {
                Append-ColoredLogLine "检查完成：自定义节点、Python 依赖和模型已全部集齐。" ([System.Drawing.Color]::FromArgb(34, 197, 94))
                Set-PrimaryAction "check"
                $status.Text = "本地内容已全部集齐。"
                [System.Windows.Forms.MessageBox]::Show($form, "检查通过，自定义节点、Python 依赖和模型均已集齐。", "检查完成", "OK", "Information") | Out-Null
            } elseif ($Code -eq 10) {
                Set-PrimaryAction "install"
                $status.Text = "发现缺失，已切换为「安装依赖」。"
                [System.Windows.Forms.MessageBox]::Show($form, "发现自定义节点或 Python 依赖缺失。`n`n按钮已切换为「安装依赖」。", "检查结果", "OK", "Information") | Out-Null
            } elseif ($Code -eq 11) {
                Set-PrimaryAction "download"
                $status.Text = "发现模型缺失，已切换为「下载模型」。"
                [System.Windows.Forms.MessageBox]::Show($form, "发现模型缺失或不完整。`n`n按钮已切换为「下载模型」，可选择自动下载或手动下载。", "检查结果", "OK", "Information") | Out-Null
            } else {
                Set-PrimaryAction "check"
                $status.Text = "检查未通过，请查看日志。"
                [System.Windows.Forms.MessageBox]::Show($form, "检查未完成，请查看日志中带 [失败] 的提示。", "检查结果", "OK", "Warning") | Out-Null
            }
        } elseif ($mode -eq "install") {
            if ($Code -eq 0) {
                Append-ColoredLogLine "自定义节点和 Python 依赖安装完成。" ([System.Drawing.Color]::FromArgb(34, 197, 94))
                Set-PrimaryAction "check"
                $status.Text = "安装完成，请重新启动 ComfyUI。"
                [System.Windows.Forms.MessageBox]::Show($form, "安装完成。请关闭并重新启动 ComfyUI，让新节点和依赖生效。", "安装完成", "OK", "Information") | Out-Null
            } elseif ($Code -eq 11) {
                Append-ColoredLogLine "自定义节点和 Python 依赖安装完成，仍有模型缺失。" ([System.Drawing.Color]::FromArgb(34, 197, 94))
                Set-PrimaryAction "download"
                $status.Text = "依赖已安装，模型缺失，已切换为「下载模型」。"
                [System.Windows.Forms.MessageBox]::Show($form, "节点和 Python 依赖已安装。`n`n仍有模型缺失，按钮已切换为「下载模型」。", "安装完成", "OK", "Information") | Out-Null
            } else {
                Set-PrimaryAction "install"
                $status.Text = "安装未完成，请查看日志。"
                [System.Windows.Forms.MessageBox]::Show($form, "安装未完成。请查看日志中带 [失败] 的提示，处理后再次点击。", "安装未完成", "OK", "Error") | Out-Null
            }
        } elseif ($mode -eq "download") {
            if ($Code -eq 0) {
                Append-ColoredLogLine "模型下载完成。" ([System.Drawing.Color]::FromArgb(34, 197, 94))
                Set-PrimaryAction "check"
                $status.Text = "模型下载完成，请重新启动 ComfyUI。"
                [System.Windows.Forms.MessageBox]::Show($form, "模型已下载并校验完成。`n`n请重新启动 ComfyUI。", "下载完成", "OK", "Information") | Out-Null
            } else {
                Set-PrimaryAction "download"
                $status.Text = "下载未完成，可再次点击继续。"
                [System.Windows.Forms.MessageBox]::Show($form, "自动下载未完成。`n`n已下载部分会保留，再次点击「下载模型」可继续。", "下载未完成", "OK", "Warning") | Out-Null
            }
        }
    }

    $script:Timer.Add_Tick({
        try {
            Read-WorkerLog
            if ($script:Worker -and $script:Worker.HasExited) {
                $code = $script:Worker.ExitCode
                & $finishHandler $code
            }
        } catch {
            # 窗口关闭或进程退出期间忽略尾日志读取错误
        }
    })

    $startWorker = {
        param([string]$Mode, [string]$RootPath)
        if ($script:Worker) { return }
        $script:WorkerLog = Join-Path ([IO.Path]::GetTempPath()) ("VideoRemovalInstaller_" + [guid]::NewGuid().ToString("N") + ".log")
        $argParts = @(
            "-NoProfile", "-ExecutionPolicy", "Bypass", "-STA",
            "-File", ('"' + $PSCommandPath + '"'),
            "-Root", ('"' + $RootPath + '"'),
            "-LogFile", ('"' + $script:WorkerLog + '"')
        )
        if ($Mode -eq "check") {
            $argParts += "-CheckOnly"
            $script:WorkerMode = "check"
            $status.Text = "正在检查依赖、模型和自定义节点，请稍候..."
        } elseif ($Mode -eq "download") {
            $argParts += "-Download"
            $script:WorkerMode = "download"
            $status.Text = "正在自动下载模型，请稍候。下载期间不要启动 ComfyUI..."
        } else {
            $argParts += "-Install"
            $script:WorkerMode = "install"
            $status.Text = "正在安装或更新，请稍候。安装期间不要启动 ComfyUI..."
        }
        $logBox.Clear()
        $logBox.SelectionColor = $logBox.ForeColor
        $logBox.SelectionFont = $logBox.Font
        $script:LogLinks = @()
        $script:LogShownLength = 0
        Set-Busy $true
        $script:Worker = Start-Process -FilePath "powershell.exe" -ArgumentList ($argParts -join " ") -WindowStyle Hidden -PassThru
        $script:Timer.Start()
    }

    $btnInstall.Add_Click({
        try {
            $ctx = Get-InstallContext -SelectedPath $pathBox.Text
        } catch {
            [System.Windows.Forms.MessageBox]::Show($form, $_.Exception.Message, "请选择正确的目录", "OK", "Warning") | Out-Null
            return
        }
        if ($script:PrimaryAction -eq "check") {
            $status.Text = "已识别：$($ctx.Layout)"
            & $startWorker "check" $ctx.SelectedRoot
            return
        }
        if ($script:PrimaryAction -eq "install") {
            & $startWorker "install" $ctx.SelectedRoot
            return
        }
        $missing = @(Get-ModelStates $ctx | Where-Object { $_.State -ne "完整" })
        if ($missing.Count -eq 0) {
            & $startWorker "check" $ctx.SelectedRoot
            return
        }
        $choice = Show-DownloadChoiceDialog $form $missing
        if ($choice -eq "auto") {
            & $startWorker "download" $ctx.SelectedRoot
        } elseif ($choice -eq "manual") {
            Show-ManualDownloadDialog $form $missing
        }
    })

    $form.Add_FormClosing({
        param($sender, $eventArgs)
        if ($script:Worker -and -not $script:Worker.HasExited) {
            $answer = [System.Windows.Forms.MessageBox]::Show($form, "任务仍在进行，确定停止并退出吗？", "确认退出", "YesNo", "Warning", "Button2")
            if ($answer -ne [System.Windows.Forms.DialogResult]::Yes) {
                $eventArgs.Cancel = $true
                return
            }
            try {
                Start-Process -FilePath "taskkill.exe" -ArgumentList @("/PID", $script:Worker.Id, "/T", "/F") -WindowStyle Hidden -Wait | Out-Null
            } catch {
                try { $script:Worker.Kill() } catch { }
            }
        }
        $script:Timer.Stop()
        if ($script:WorkerLog -and (Test-Path -LiteralPath $script:WorkerLog)) {
            Remove-Item -LiteralPath $script:WorkerLog -Force -ErrorAction SilentlyContinue
        }
    })

    $btnClose.Add_Click({ $form.Close() })

    $logBox.Add_MouseMove({
        param($sender, $e)
        $hit = Get-LogLinkAt $e.X $e.Y
        $cursor = if ($hit) { [System.Windows.Forms.Cursors]::Hand } else { [System.Windows.Forms.Cursors]::Default }
        if ($sender.Cursor -ne $cursor) { $sender.Cursor = $cursor }
    })

    $logBox.Add_MouseClick({
        param($sender, $e)
        if ($e.Button -ne [System.Windows.Forms.MouseButtons]::Left) { return }
        if ($logBox.SelectionLength -gt 0) { return }
        $hit = Get-LogLinkAt $e.X $e.Y
        if (-not $hit) { return }
        $url = $hit.Url
        try { Start-Process $url } catch { }
        try { [System.Windows.Forms.Clipboard]::SetText($url) } catch { }
        try {
            Append-ColoredLogLine "[链接] 已打开并复制：$url" ([System.Drawing.Color]::FromArgb(186, 230, 253))
        } catch { }
    })

    [System.Windows.Forms.Application]::Run($form)
}

if ($Install -or $CheckOnly -or $Download) {
    Invoke-Worker
} else {
    Show-InstallerWindow
}
