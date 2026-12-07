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
                name.Equals("PWD", StringComparison.OrdinalIgnoreCase))
            {
                env[name] = (string)item.Value;
            }
        }
        var capture = new { args, cwd = Environment.CurrentDirectory, env };
        string captureFile = Environment.GetEnvironmentVariable("BUDDY_TEST_CAPTURE");
        string json = new JavaScriptSerializer().Serialize(capture);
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
