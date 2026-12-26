param(
    [string]$ReleaseDir = "$PSScriptRoot\..\build\windows\x64\runner\Release",
    [string]$OutputExe = "$PSScriptRoot\..\dist\UnitySetup.exe",
    [string]$IconPath = "$PSScriptRoot\..\windows\runner\resources\app_icon.ico",
    [string]$AppVersion = "1.0.0.1"
)

$ErrorActionPreference = "Stop"

$ReleaseDir = (Resolve-Path $ReleaseDir).Path
$IconPath = (Resolve-Path $IconPath).Path
$OutputDir = Split-Path -Parent $OutputExe
if (-not (Test-Path $OutputDir)) {
    New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
}
$OutputExe = Join-Path (Resolve-Path $OutputDir).Path (Split-Path -Leaf $OutputExe)

$CscPath = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if (-not (Test-Path $CscPath)) {
    throw ".NET Framework C# compiler not found at $CscPath"
}

$MainExe = Join-Path $ReleaseDir "unity.exe"
$DataDir = Join-Path $ReleaseDir "data"
if (-not (Test-Path $MainExe) -or -not (Test-Path $DataDir)) {
    throw "Missing Windows release artifacts in $ReleaseDir. Run 'flutter build windows --release' first."
}

$StageRoot = Join-Path $env:TEMP ("unity_setup_stage_" + [guid]::NewGuid().ToString("N"))
$PayloadStage = Join-Path $StageRoot "payload"
$PayloadZip = Join-Path $StageRoot "payload.zip"
$InstallerCs = Join-Path $StageRoot "UnitySetup.cs"

try {
    New-Item -ItemType Directory -Path $PayloadStage -Force | Out-Null

    # Copy runtime files only (exclude linker .lib/.exp/.pdb artifacts)
    Get-ChildItem -Path $ReleaseDir -File | Where-Object {
        $_.Extension -in @(".exe", ".dll")
    } | ForEach-Object {
        Copy-Item -Path $_.FullName -Destination (Join-Path $PayloadStage $_.Name) -Force
    }
    Copy-Item -Path $DataDir -Destination (Join-Path $PayloadStage "data") -Recurse -Force

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::CreateFromDirectory(
        $PayloadStage,
        $PayloadZip,
        [System.IO.Compression.CompressionLevel]::Optimal,
        $false
    )

    $CsSource = @'
using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Threading.Tasks;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyTitle("UNITY Setup")]
[assembly: AssemblyDescription("UNITY Manufacturing & Production Tracking Installer")]
[assembly: AssemblyProduct("UNITY")]
[assembly: AssemblyVersion("__APP_VERSION__")]
[assembly: AssemblyFileVersion("__APP_VERSION__")]

namespace UnitySetup
{
    internal static class Program
    {
        private const string AppName = "UNITY";
        private const string AppDisplayName = "UNITY Manufacturing ERP";
        private const string AppExeName = "unity.exe";
        private const string AppVersionText = "__APP_VERSION__";
        private const string PayloadResourceName = "UnitySetup.payload.zip";

        [STAThread]
        private static int Main(string[] args)
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);

            bool silent = false;
            string customDir = null;
            foreach (string arg in args)
            {
                if (string.Equals(arg, "/S", StringComparison.OrdinalIgnoreCase) ||
                    string.Equals(arg, "--silent", StringComparison.OrdinalIgnoreCase))
                {
                    silent = true;
                }
                else if (arg.StartsWith("/D=", StringComparison.OrdinalIgnoreCase))
                {
                    customDir = arg.Substring(3).Trim('"');
                }
            }

            string defaultDir = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "Programs",
                AppName
            );

            if (silent)
            {
                try
                {
                    string targetDir = string.IsNullOrWhiteSpace(customDir) ? defaultDir : customDir;
                    InstallFiles(targetDir, true, true);
                    return 0;
                }
                catch (Exception ex)
                {
                    MessageBox.Show("Silent installation failed:\n" + ex.Message, AppDisplayName, MessageBoxButtons.OK, MessageBoxIcon.Error);
                    return 1;
                }
            }

            using (var form = new SetupForm(string.IsNullOrWhiteSpace(customDir) ? defaultDir : customDir))
            {
                Application.Run(form);
            }
            return 0;
        }

        internal static void InstallFiles(string installDir, bool createDesktopShortcut, bool createStartMenuShortcut)
        {
            if (string.IsNullOrWhiteSpace(installDir))
                throw new ArgumentException("Installation folder cannot be empty.");

            // Stop running instances from the same install folder if any
            string targetExePath = Path.GetFullPath(Path.Combine(installDir, AppExeName));
            foreach (Process proc in Process.GetProcessesByName("unity"))
            {
                try
                {
                    if (proc.MainModule != null &&
                        string.Equals(Path.GetFullPath(proc.MainModule.FileName), targetExePath, StringComparison.OrdinalIgnoreCase))
                    {
                        proc.Kill();
                        proc.WaitForExit(5000);
                    }
                }
                catch
                {
                    // Ignore inaccessible processes
                }
            }

            Directory.CreateDirectory(installDir);

            using (Stream resourceStream = Assembly.GetExecutingAssembly().GetManifestResourceStream(PayloadResourceName))
            {
                if (resourceStream == null)
                    throw new InvalidOperationException("Embedded setup payload is missing.");

                using (var archive = new ZipArchive(resourceStream, ZipArchiveMode.Read))
                {
                    string rootFull = Path.GetFullPath(installDir);
                    if (!rootFull.EndsWith(Path.DirectorySeparatorChar.ToString()))
                        rootFull += Path.DirectorySeparatorChar;

                    foreach (ZipArchiveEntry entry in archive.Entries)
                    {
                        string relPath = entry.FullName.Replace('/', Path.DirectorySeparatorChar);
                        string destPath = Path.GetFullPath(Path.Combine(installDir, relPath));
                        if (!destPath.StartsWith(rootFull, StringComparison.OrdinalIgnoreCase))
                            throw new IOException("Blocked unsafe path in archive: " + entry.FullName);

                        if (string.IsNullOrEmpty(entry.Name))
                        {
                            Directory.CreateDirectory(destPath);
                            continue;
                        }

                        string parentDir = Path.GetDirectoryName(destPath);
                        if (!string.IsNullOrEmpty(parentDir))
                            Directory.CreateDirectory(parentDir);

                        entry.ExtractToFile(destPath, true);
                    }
                }
            }

            string exePath = Path.Combine(installDir, AppExeName);
            string uninstallerBat = WriteUninstallerScript(installDir);

            if (createDesktopShortcut)
            {
                string desktopLnk = Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory),
                    AppDisplayName + ".lnk"
                );
                CreateShortcut(desktopLnk, exePath, installDir, AppDisplayName);
            }

            if (createStartMenuShortcut)
            {
                string programsDir = Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.StartMenu),
                    "Programs",
                    AppName
                );
                Directory.CreateDirectory(programsDir);
                CreateShortcut(Path.Combine(programsDir, AppDisplayName + ".lnk"), exePath, installDir, AppDisplayName);
                CreateShortcut(Path.Combine(programsDir, "Uninstall " + AppName + ".lnk"), uninstallerBat, installDir, "Uninstall " + AppDisplayName, exePath);
            }

            RegisterUninstallEntry(installDir, exePath, uninstallerBat);
        }

        private static string WriteUninstallerScript(string installDir)
        {
            string tempScript = Path.Combine(installDir, "uninstall.cmd");
            string desktopLnk = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory),
                AppDisplayName + ".lnk"
            );
            string startMenuDir = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.StartMenu),
                "Programs",
                AppName
            );

            string script =
                "@echo off\r\n" +
                "taskkill /F /IM unity.exe >nul 2>&1\r\n" +
                "timeout /t 1 /nobreak >nul\r\n" +
                "if exist \"" + desktopLnk + "\" del /f /q \"" + desktopLnk + "\" >nul 2>&1\r\n" +
                "if exist \"" + startMenuDir + "\" rmdir /s /q \"" + startMenuDir + "\" >nul 2>&1\r\n" +
                "reg delete \"HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\UnityERP\" /f >nul 2>&1\r\n" +
                "cd /d \"%TEMP%\"\r\n" +
                "start \"\" /b cmd /c timeout /t 2 /nobreak ^>nul ^& rmdir /s /q \"" + installDir + "\"\r\n";

            File.WriteAllText(tempScript, script);
            return tempScript;
        }

        private static void RegisterUninstallEntry(string installDir, string exePath, string uninstallerBat)
        {
            using (RegistryKey key = Registry.CurrentUser.CreateSubKey(@"Software\Microsoft\Windows\CurrentVersion\Uninstall\UnityERP"))
            {
                if (key == null) return;
                key.SetValue("DisplayName", AppDisplayName);
                key.SetValue("DisplayVersion", AppVersionText);
                key.SetValue("DisplayIcon", exePath);
                key.SetValue("InstallLocation", installDir);
                key.SetValue("Publisher", "UNITY");
                key.SetValue("UninstallString", "cmd.exe /c \"" + uninstallerBat + "\"");
                key.SetValue("NoModify", 1, RegistryValueKind.DWord);
                key.SetValue("NoRepair", 1, RegistryValueKind.DWord);
            }
        }

        private static void CreateShortcut(string shortcutPath, string targetPath, string workingDir, string description, string iconPath = null)
        {
            Type shellType = Type.GetTypeFromProgID("WScript.Shell");
            if (shellType == null) return;

            object shell = Activator.CreateInstance(shellType);
            object shortcut = shellType.InvokeMember(
                "CreateShortcut",
                BindingFlags.InvokeMethod,
                null,
                shell,
                new object[] { shortcutPath }
            );

            Type shortcutType = shortcut.GetType();
            shortcutType.InvokeMember("TargetPath", BindingFlags.SetProperty, null, shortcut, new object[] { targetPath });
            shortcutType.InvokeMember("WorkingDirectory", BindingFlags.SetProperty, null, shortcut, new object[] { workingDir });
            shortcutType.InvokeMember("Description", BindingFlags.SetProperty, null, shortcut, new object[] { description });
            shortcutType.InvokeMember("IconLocation", BindingFlags.SetProperty, null, shortcut, new object[] { (iconPath ?? targetPath) + ",0" });
            shortcutType.InvokeMember("Save", BindingFlags.InvokeMethod, null, shortcut, null);
        }
    }

    internal sealed class SetupForm : Form
    {
        private readonly TextBox _pathBox;
        private readonly Button _browseButton;
        private readonly CheckBox _desktopCheck;
        private readonly CheckBox _startMenuCheck;
        private readonly CheckBox _launchCheck;
        private readonly ProgressBar _progressBar;
        private readonly Label _statusLabel;
        private readonly Button _installButton;
        private readonly Button _cancelButton;

        public SetupForm(string defaultPath)
        {
            Text = "UNITY Manufacturing ERP — Setup";
            StartPosition = FormStartPosition.CenterScreen;
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = false;
            ClientSize = new Size(500, 320);
            BackColor = Color.White;
            Font = new Font("Segoe UI", 9.5f);

            try
            {
                Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            }
            catch
            {
            }

            var headerPanel = new Panel
            {
                Dock = DockStyle.Top,
                Height = 76,
                BackColor = Color.FromArgb(15, 118, 110),
                Padding = new Padding(20, 14, 20, 12)
            };
            var titleLabel = new Label
            {
                Text = "Install UNITY Manufacturing ERP",
                ForeColor = Color.White,
                Font = new Font("Segoe UI", 13.5f, FontStyle.Bold),
                AutoSize = true,
                Location = new Point(20, 14)
            };
            var subLabel = new Label
            {
                Text = "Complete Windows Desktop Setup (Version __APP_VERSION__)",
                ForeColor = Color.FromArgb(204, 251, 241),
                Font = new Font("Segoe UI", 9f),
                AutoSize = true,
                Location = new Point(21, 44)
            };
            headerPanel.Controls.Add(titleLabel);
            headerPanel.Controls.Add(subLabel);

            var destLabel = new Label
            {
                Text = "Destination Folder:",
                Font = new Font("Segoe UI", 9.5f, FontStyle.Bold),
                Location = new Point(22, 94),
                AutoSize = true
            };

            _pathBox = new TextBox
            {
                Text = defaultPath,
                Location = new Point(22, 118),
                Size = new Size(368, 25)
            };

            _browseButton = new Button
            {
                Text = "Browse...",
                Location = new Point(398, 117),
                Size = new Size(80, 27)
            };
            _browseButton.Click += (s, e) =>
            {
                using (var dlg = new FolderBrowserDialog())
                {
                    dlg.SelectedPath = _pathBox.Text;
                    dlg.Description = "Choose installation folder for UNITY";
                    if (dlg.ShowDialog(this) == DialogResult.OK)
                    {
                        _pathBox.Text = Path.Combine(dlg.SelectedPath, "Unity");
                    }
                }
            };

            _desktopCheck = new CheckBox
            {
                Text = "Create a Desktop shortcut",
                Checked = true,
                AutoSize = true,
                Location = new Point(22, 156)
            };

            _startMenuCheck = new CheckBox
            {
                Text = "Create Start Menu shortcuts",
                Checked = true,
                AutoSize = true,
                Location = new Point(22, 182)
            };

            _launchCheck = new CheckBox
            {
                Text = "Launch UNITY after installation",
                Checked = true,
                AutoSize = true,
                Location = new Point(22, 208)
            };

            _progressBar = new ProgressBar
            {
                Location = new Point(22, 240),
                Size = new Size(456, 18),
                Style = ProgressBarStyle.Blocks
            };

            _statusLabel = new Label
            {
                Text = "Ready to install runtime files, DLLs, and shortcuts.",
                ForeColor = Color.FromArgb(71, 85, 105),
                Location = new Point(22, 264),
                Size = new Size(270, 24)
            };

            _installButton = new Button
            {
                Text = "Install",
                Location = new Point(306, 274),
                Size = new Size(84, 30),
                BackColor = Color.FromArgb(15, 118, 110),
                ForeColor = Color.White,
                FlatStyle = FlatStyle.Flat
            };
            _installButton.FlatAppearance.BorderSize = 0;
            _installButton.Click += async (s, e) => await StartInstallAsync();

            _cancelButton = new Button
            {
                Text = "Cancel",
                Location = new Point(398, 274),
                Size = new Size(80, 30)
            };
            _cancelButton.Click += (s, e) => Close();

            Controls.Add(headerPanel);
            Controls.Add(destLabel);
            Controls.Add(_pathBox);
            Controls.Add(_browseButton);
            Controls.Add(_desktopCheck);
            Controls.Add(_startMenuCheck);
            Controls.Add(_launchCheck);
            Controls.Add(_progressBar);
            Controls.Add(_statusLabel);
            Controls.Add(_installButton);
            Controls.Add(_cancelButton);
        }

        private async Task StartInstallAsync()
        {
            string installDir = _pathBox.Text.Trim();
            bool desktop = _desktopCheck.Checked;
            bool startMenu = _startMenuCheck.Checked;
            bool launch = _launchCheck.Checked;

            _installButton.Enabled = false;
            _cancelButton.Enabled = false;
            _browseButton.Enabled = false;
            _pathBox.Enabled = false;
            _progressBar.Style = ProgressBarStyle.Marquee;
            _statusLabel.Text = "Extracting application files and creating shortcuts...";

            try
            {
                await Task.Run(() => Program.InstallFiles(installDir, desktop, startMenu));
                _progressBar.Style = ProgressBarStyle.Blocks;
                _progressBar.Value = 100;
                _statusLabel.Text = "Installation complete!";

                if (launch)
                {
                    string exePath = Path.Combine(installDir, "unity.exe");
                    if (File.Exists(exePath))
                    {
                        Process.Start(new ProcessStartInfo(exePath) { WorkingDirectory = installDir });
                    }
                    Close();
                }
                else
                {
                    MessageBox.Show(
                        "UNITY Manufacturing ERP was installed successfully to:\n" + installDir,
                        "Setup Complete",
                        MessageBoxButtons.OK,
                        MessageBoxIcon.Information
                    );
                    Close();
                }
            }
            catch (Exception ex)
            {
                _progressBar.Style = ProgressBarStyle.Blocks;
                _progressBar.Value = 0;
                _statusLabel.Text = "Installation failed.";
                _installButton.Enabled = true;
                _cancelButton.Enabled = true;
                _browseButton.Enabled = true;
                _pathBox.Enabled = true;
                MessageBox.Show("Installation failed:\n" + ex.Message, "Setup Error", MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
        }
    }
}
'@

    $CsSource = $CsSource.Replace("__APP_VERSION__", $AppVersion)
    Set-Content -Path $InstallerCs -Value $CsSource -Encoding UTF8

    & $CscPath `
        /nologo `
        /target:winexe `
        /optimize+ `
        /platform:x64 `
        /win32icon:"$IconPath" `
        /out:"$OutputExe" `
        /resource:"$PayloadZip,UnitySetup.payload.zip" `
        /reference:System.dll `
        /reference:System.Core.dll `
        /reference:System.Drawing.dll `
        /reference:System.Windows.Forms.dll `
        /reference:System.IO.Compression.dll `
        /reference:System.IO.Compression.FileSystem.dll `
        "$InstallerCs"

    if ($LASTEXITCODE -ne 0) {
        throw "csc.exe failed with exit code $LASTEXITCODE"
    }

    $OutInfo = Get-Item $OutputExe
    Write-Host ("Created single-file setup installer: {0} ({1:N2} MB)" -f $OutInfo.FullName, ($OutInfo.Length / 1MB))
}
finally {
    if (Test-Path $StageRoot) {
        Remove-Item -Path $StageRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
