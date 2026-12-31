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
                name.Equals("TMP", StringComparison.OrdinalIgnoreCase) ||
                name.Equals("PWD", StringComparison.OrdinalIgnoreCase) ||
                name.Equals("BUDDY_API_KEY", StringComparison.OrdinalIgnoreCase) ||
                name.Equals("BUDDY_KEENABLE_KEY", StringComparison.OrdinalIgnoreCase))
            {
                env[name] = (string)item.Value;
            }
        }
        var capture = new { args, cwd = Environment.CurrentDirectory, env };
        string captureFile = Environment.GetEnvironmentVariable("BUDDY_TEST_CAPTURE");
        string json = new JavaScriptSerializer().Serialize(capture);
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
        if (args.Length > 0 && args[0] == "pair")
        {
            File.WriteAllText(captureFile, json);
            Console.WriteLine("Open a link to connect. Links work once and expire in 5 minutes.");
            Console.WriteLine("  https://example.invalid/auth/connect/fixture-token");
            return 0;
        }
        if (args.Length > 0 && args[0] == "service")
        {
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
