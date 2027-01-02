using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Web.Script.Serialization;

class FakeOpencode
{
    static int Main(string[] args)
    {
        var env = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        foreach (DictionaryEntry item in Environment.GetEnvironmentVariables())
        {
            string name = (string)item.Key;
            if (name.StartsWith("OPENCODE_", StringComparison.OrdinalIgnoreCase) ||
                name.StartsWith("XDG_", StringComparison.OrdinalIgnoreCase) ||
                name.Equals("TEMP", StringComparison.OrdinalIgnoreCase) ||
                name.Equals("TMPDIR", StringComparison.OrdinalIgnoreCase) ||
                name.Equals("TMP", StringComparison.OrdinalIgnoreCase) ||
                name.Equals("PWD", StringComparison.OrdinalIgnoreCase) ||
                name.Equals("BUDDY_HOME", StringComparison.OrdinalIgnoreCase) ||
                name.Equals("BUDDY_API_KEY", StringComparison.OrdinalIgnoreCase) ||
                name.Equals("BUDDY_KEENABLE_KEY", StringComparison.OrdinalIgnoreCase))
            {
                env[name] = (string)item.Value;
            }
        }
        var capture = new { args, cwd = Environment.CurrentDirectory, env };
        string captureFile = Environment.GetEnvironmentVariable("BUDDY_TEST_CAPTURE");
        string json = new JavaScriptSerializer().Serialize(capture);
        if (args.Length > 0 && args[0] == "run")
        {
            File.WriteAllText(captureFile + ".run", json);
            if (Environment.GetEnvironmentVariable("BUDDY_TEST_RUN_HANG") == "1")
            {
                System.Threading.Thread.Sleep(120000);
                return 0;
            }
            string limit = Environment.GetEnvironmentVariable("BUDDY_TEST_RUN_FREE_LIMIT");
            if (Environment.GetEnvironmentVariable("BUDDY_TEST_RUN_FAIL") == "1") { limit = "Free usage exceeded, subscribe to Go"; }
            if (!string.IsNullOrEmpty(limit))
            {
                string settings = Path.Combine(env["XDG_CONFIG_HOME"], "..", "buddy-settings.json");
                File.WriteAllText(captureFile + ".run-settings", File.Exists(settings) ? File.ReadAllText(settings) : "");
                Console.Error.WriteLine("\u001b[91m\u001b[1mError: \u001b[0m" + limit);
                return 1;
            }
            if (Environment.GetEnvironmentVariable("BUDDY_TEST_RUN_ERROR") == "1")
            {
                Console.Error.WriteLine("Error: fixture failure");
                return 1;
            }
            string model = Environment.GetEnvironmentVariable("BUDDY_TEST_RUN_MODEL");
            if (!string.IsNullOrEmpty(model))
            {
                Console.OutputEncoding = new System.Text.UTF8Encoding(false);
                Console.Error.WriteLine("\u001b[90m> build \u00b7 \u001b[0m" + model + "\u001b[0m");
            }
            string state = Environment.GetEnvironmentVariable("BUDDY_TEST_RUN_STATE");
            if (!string.IsNullOrEmpty(state))
            {
                string dir = Path.Combine(env["XDG_STATE_HOME"], "opencode");
                Directory.CreateDirectory(dir);
                File.WriteAllText(Path.Combine(dir, "buddy-free-model.json"), new JavaScriptSerializer().Serialize(new { model = state }));
            }
            if (Environment.GetEnvironmentVariable("BUDDY_TEST_RUN_EMPTY") != "1") { Console.WriteLine("OK"); }
            return 0;
        }
        if (args.Length > 0 && args[0] == "api")
        {
            string method = args.Length > 1 ? args[1] : "";
            string path = args.Length > 2 ? args[2] : "";
            string body = null;
            for (int i = 3; i < args.Length - 1; i++) { if (args[i] == "-d") { body = args[i + 1]; } }
            var apiRecord = new Dictionary<string, object> { { "method", method }, { "path", path }, { "body", body } };
            File.AppendAllText(captureFile + ".api", new JavaScriptSerializer().Serialize(apiRecord) + "\n");
            string name = "Scheduled check-in";
            if (!string.IsNullOrEmpty(body))
            {
                try
                {
                    var parsedBody = new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(body);
                    object value;
                    if (parsedBody != null && parsedBody.TryGetValue("name", out value) && value != null) { name = (string)value; }
                }
                catch (Exception)
                {
                    name = "Scheduled check-in";
                }
            }
            string escapedName = name.Replace("\\", "\\\\").Replace("\"", "\\\"");
            if (method == "GET" && path == "/api/experimental/automation")
            {
                if (Environment.GetEnvironmentVariable("BUDDY_TEST_AUTOMATIONS_FAIL") == "1")
                {
                    Console.Error.WriteLine("Automation list failed");
                    return 1;
                }
                string automationsFile = Environment.GetEnvironmentVariable("BUDDY_TEST_AUTOMATIONS");
                if (automationsFile != null && File.Exists(automationsFile))
                {
                    Console.Write(File.ReadAllText(automationsFile));
                    return 0;
                }
                Console.WriteLine("{\"data\":[]}");
                return 0;
            }
            if (method == "POST" && path == "/api/session")
            {
                Console.WriteLine("{\"data\":{\"id\":\"ses_scheduled_fixture\",\"title\":\"" + escapedName + "\"}}");
                return 0;
            }
            if (method == "POST" && path == "/api/experimental/automation")
            {
                Console.WriteLine("{\"data\":{\"id\":\"aut_fixture\",\"name\":\"" + escapedName + "\",\"status\":\"active\",\"nextDueAt\":1790000000000}}");
                return 0;
            }
            if (method == "DELETE") { return 0; }
            Console.WriteLine("{\"data\":{\"id\":\"aut_fixture\",\"name\":\"" + escapedName + "\",\"status\":\"active\",\"lastOutcome\":\"ok\",\"lastOutput\":\"fixture\"}}");
            return 0;
        }
        if (args.Length > 1 && args[0] == "session" && args[1] == "delete")
        {
            File.AppendAllText(captureFile + ".deletes", json + "\n");
            return 0;
        }
        if (args.Length > 1 && args[0] == "session" && args[1] == "export")
        {
            File.AppendAllText(captureFile + ".exports", json + "\n");
            Console.WriteLine("{\"session\":\"exported\"}");
            return 0;
        }
        if (args.Length > 0 && args[0] == "sleep")
        {
            System.Threading.Thread.Sleep(60000);
            return 0;
        }
        if (args.Length > 0 && args[0] == "pair")
        {
            File.WriteAllText(captureFile, json);
            // The real program writes UTF-8 whatever the console's code page is.
            var pairOut = new StreamWriter(Console.OpenStandardOutput(), new System.Text.UTF8Encoding(false));
            pairOut.AutoFlush = true;
            Console.SetOut(pairOut);
            string pairFail = Environment.GetEnvironmentVariable("BUDDY_TEST_PAIR_FAIL");
            if (!string.IsNullOrEmpty(pairFail) && pairFail != "1")
            {
                Console.Error.WriteLine("Setting up remote access; this can take a minute...\nOpenTunnelClientError: Failed to create tunnel: " + pairFail + "\n    at q (B:/~BUN/root/chunk.js:9:9382)");
                return 1;
            }
            if (pairFail == "1")
            {
                Console.WriteLine("raw pairing output that must stay hidden");
                Console.WriteLine("  https://example.invalid/auth/connect/fixture-token");
                Console.Error.WriteLine("System.Exception: raw pairing stack trace that must stay hidden");
                return 1;
            }
            if (Environment.GetEnvironmentVariable("BUDDY_TEST_PAIR_HANG") == "1")
            {
                var child = System.Diagnostics.Process.Start(Environment.GetCommandLineArgs()[0], "sleep");
                File.WriteAllText(captureFile + ".child", child.Id.ToString());
                System.Threading.Thread.Sleep(60000);
                return 0;
            }
            Console.Error.WriteLine("Setting up remote access; this can take a minute...");
            Console.WriteLine("\u001b[90m\u2502\u001b[0m");
            Console.WriteLine("\u001b[90m\u2502\u001b[0m  This will expose your OpenCode server to the internet.");
            Console.WriteLine("\u001b[90m\u2502\u001b[0m  Traffic is end-to-end encrypted, and access requires your server password.");
            Console.WriteLine("\u001b[90m\u2502\u001b[0m  To pair locally instead, run `opencode pair` without the --remote flag.");
            Console.WriteLine("\u001b[90m\u2502\u001b[0m  Pairing detail line that is not known: keep me.");
            Console.WriteLine("Open a link to connect. Links work once and expire in 5 minutes.");
            Console.WriteLine("  https://example.invalid/auth/connect/fixture-token");
            Console.WriteLine("  \u2584\u2584\u2584\u2584\u2584\u2584\u2584\u2584\u2584\u2584\u2584\u2584");
            Console.WriteLine("  \u2588 \u2584\u2584\u2584 \u2588 \u2580\u2584\u2580\u2588 \u2588");
            return 0;
        }
        if (args.Length > 0 && args[0] == "service")
        {
            if (args.Length > 1 && args[1] == "stop") { File.AppendAllText(captureFile + ".stops", json + "\n"); }
            File.WriteAllText(captureFile, json);
            if (args.Length > 1 && args[1] == "status") { Console.WriteLine("http://127.0.0.1:4096"); }
            return 0;
        }
        if (args.Length > 0 && args[0] == "session")
        {
            File.WriteAllText(captureFile + ".session", json);
            string sessionsFile = Environment.GetEnvironmentVariable("BUDDY_TEST_SESSIONS");
            if (sessionsFile == null)
            {
                // Simulate a listing that fails after printing its first row.
                Console.WriteLine("ses_partial");
                Console.Error.WriteLine("Session list failed");
                return 1;
            }
            Console.Write(File.ReadAllText(sessionsFile));
            return 0;
        }
        File.WriteAllText(captureFile, json);
        return 17;
    }
}
