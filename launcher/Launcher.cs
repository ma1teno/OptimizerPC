// OptimizerPC.exe — оболочка приложения "Оптимизация ПК".
// Внутри лежат скрипты PowerShell (встроенные ресурсы "app/*").
// При запуске они распаковываются в %LOCALAPPDATA%\OptimizerPC\app
// и запускается графический интерфейс Setup-GUI.ps1 без окна консоли.

using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

[assembly: AssemblyTitle("PC Optimizer")]
[assembly: AssemblyDescription("Windows 11 gaming optimizer")]
[assembly: AssemblyProduct("OptimizerPC")]
[assembly: AssemblyCopyright("MIT License")]
// Номер версии подставляет build.sh (из $OptVersion в app/Common.ps1)

static class Launcher
{
    const string Prefix = "app/";

    [STAThread]
    static int Main(string[] args)
    {
        bool ru = System.Globalization.CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "ru";
        try
        {
            Assembly asm = Assembly.GetExecutingAssembly();
            string exeDir = Path.GetDirectoryName(asm.Location);
            string appDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "OptimizerPC", "app");
            Directory.CreateDirectory(appDir);

            // Файлы от прошлой версии, которых нет в этом .exe, удаляются — иначе старый скрипт мог бы подхватиться
            var names = new System.Collections.Generic.HashSet<string>(StringComparer.OrdinalIgnoreCase);
            foreach (string name in asm.GetManifestResourceNames())
                if (name.StartsWith(Prefix)) names.Add(name.Substring(Prefix.Length));
            foreach (string old in Directory.GetFiles(appDir))
                if (!names.Contains(Path.GetFileName(old))) { try { File.Delete(old); } catch (IOException) { } catch (UnauthorizedAccessException) { } }

            // Распаковка: файлы перезаписываются при каждом запуске, чтобы всегда была версия из этого .exe
            foreach (string name in asm.GetManifestResourceNames())
            {
                if (!name.StartsWith(Prefix)) continue;
                string target = Path.Combine(appDir, name.Substring(Prefix.Length));
                using (Stream src = asm.GetManifestResourceStream(name))
                using (FileStream dst = new FileStream(target, FileMode.Create, FileAccess.Write))
                {
                    src.CopyTo(dst);
                }
            }

            // 64-битный PowerShell, даже если оболочку запустили как 32-битную
            string sys = Environment.SystemDirectory;
            if (Environment.Is64BitOperatingSystem && !Environment.Is64BitProcess)
                sys = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "Sysnative");
            string ps = Path.Combine(sys, @"WindowsPowerShell\v1.0\powershell.exe");
            if (!File.Exists(ps)) ps = "powershell.exe";

            string gui = Path.Combine(appDir, "Setup-GUI.ps1");
            ProcessStartInfo psi = new ProcessStartInfo(ps);
            psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File \"" + gui + "\" -AppHome \"" + exeDir.TrimEnd('\\') + "\"";
            psi.UseShellExecute = false;
            psi.CreateNoWindow = true;
            psi.WorkingDirectory = appDir;
            Process p = Process.Start(psi);

            // Если интерфейс упал сразу при запуске — сказать об этом, а не молча исчезнуть
            if (p.WaitForExit(6000) && p.ExitCode != 0)
            {
                string err = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), @"OptimizerPC\error.txt");
                MessageBox.Show(
                    ru ? "Приложение не запустилось (код " + p.ExitCode + ").\n\nПодробности: " + err +
                         "\n\nПроверь журнал ошибок и источник файла. Оставь защиту Windows включённой."
                       : "The app failed to start (code " + p.ExitCode + ").\n\nDetails: " + err +
                         "\n\nCheck the error log and verify the download source. Keep Windows security enabled.",
                    "OptimizerPC", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }
            return 0;
        }
        catch (Exception e)
        {
            MessageBox.Show((ru ? "Не удалось запустить приложение:\n\n" : "Could not start the app:\n\n") + e.Message,
                "OptimizerPC", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}
