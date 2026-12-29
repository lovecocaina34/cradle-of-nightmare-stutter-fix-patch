using System;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Windows.Forms;

internal static class CradleLanguageLauncher
{
    private static readonly string Root = AppDomain.CurrentDomain.BaseDirectory;

    private static bool Available(string edition)
    {
        string folder = Path.Combine(Root, edition);
        return File.Exists(Path.Combine(folder, "Game.exe")) &&
            File.Exists(Path.Combine(folder, "mkxp.json")) &&
            File.Exists(Path.Combine(folder, "Data", "Scripts.rvdata2"));
    }

    private static string ChooseLanguage()
    {
        using (var form = new Form())
        {
            form.Text = "Cradle of Nightmare — Smooth Edition";
            form.ClientSize = new Size(360, 174);
            form.FormBorderStyle = FormBorderStyle.FixedDialog;
            form.MaximizeBox = false;
            form.MinimizeBox = false;
            form.StartPosition = FormStartPosition.CenterScreen;
            form.Font = new Font("Segoe UI", 10F);
            var title = new Label { Text = "Select language  /  选择语言", AutoSize = false,
                TextAlign = ContentAlignment.MiddleCenter, Bounds = new Rectangle(10, 12, 340, 36),
                Font = new Font("Microsoft YaHei UI", 11F) };
            var english = new Button { Text = "English", Bounds = new Rectangle(32, 57, 296, 43),
                Enabled = Available("en_us"), DialogResult = DialogResult.Yes };
            var chinese = new Button { Text = "简体中文", Bounds = new Rectangle(32, 112, 296, 43),
                Font = new Font("Microsoft YaHei UI", 11F), Enabled = Available("zh_cn"), DialogResult = DialogResult.No };
            form.Controls.AddRange(new Control[] { title, english, chinese });
            form.AcceptButton = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "zh" && chinese.Enabled ? chinese : english;
            var result = form.ShowDialog();
            if (result == DialogResult.Yes) return "en_us";
            if (result == DialogResult.No) return "zh_cn";
            return null;
        }
    }

    [STAThread]
    private static int Main(string[] args)
    {
        // The Steam launch option appends the original command.  Never
        // execute it; recognize only these fixed, optional local switches.
        if (Array.IndexOf(args, "--validate") >= 0)
            return Available("en_us") && Available("zh_cn") ? 0 : 1;
        try
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            string edition = Array.IndexOf(args, "--edition=en_us") >= 0 ? "en_us" :
                Array.IndexOf(args, "--edition=zh_cn") >= 0 ? "zh_cn" : ChooseLanguage();
            if (edition == null) return 0;
            if (!Available(edition)) throw new FileNotFoundException("Selected Smooth Edition is not installed: " + edition);
            string folder = Path.Combine(Root, edition);
            var start = new ProcessStartInfo(Path.Combine(folder, "Game.exe")) {
                WorkingDirectory = folder, UseShellExecute = false
            };
            // The selected runtime loads directly, without showing a second
            // selection screen. Preserve the Steam environment if present.
            start.EnvironmentVariables["CRADLE_LANG_PICKED"] = "1";
            if (String.IsNullOrEmpty(start.EnvironmentVariables["SteamAppId"]))
                start.EnvironmentVariables["SteamAppId"] = "3469850";
            if (String.IsNullOrEmpty(start.EnvironmentVariables["SteamGameId"]))
                start.EnvironmentVariables["SteamGameId"] = "3469850";
            using (var process = Process.Start(start))
            {
                if (process == null) throw new InvalidOperationException("The game could not be started.");
                // Keep Steam's launching process alive until the chosen game
                // exits; no second game runtime or background rendering.
                process.WaitForExit();
                return process.ExitCode;
            }
        }
        catch (Exception error)
        {
            MessageBox.Show(error.Message, "Smooth Edition — launch failed", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}
