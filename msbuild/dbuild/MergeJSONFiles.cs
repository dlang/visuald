using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using Microsoft.Build.Framework;
using Microsoft.Build.Utilities;

namespace dbuild
{
    // Combines the browse information files written by the individual compilation units into
    // the single file configured for the project (see "_sanitizeOptions" in dcompile.targets).
    // The compiler writes a JSON array of the modules it compiled, so the arrays of the parts
    // only have to be concatenated.
    public class MergeJSONFiles : Task
    {
        // The DCompile items. Their "_JSONFileMerged" metadata is the file configured for the
        // project (only set for the files that have been split up), their "JSONFile" metadata
        // names the file written by the compilation unit of the source file.
        [Required]
        public ITaskItem[] DCompileItems { get; set; }

        // Trace which files are merged into which file.
        public bool DebugTracking { get; set; }

        public override bool Execute()
        {
            List<string> targets = new List<string>();
            Dictionary<string, List<string>> parts =
                new Dictionary<string, List<string>>(StringComparer.OrdinalIgnoreCase);

            foreach (ITaskItem item in DCompileItems)
            {
                string target = item.GetMetadata("_JSONFileMerged");
                if (string.IsNullOrEmpty(target))
                    continue;
                if (!targets.Contains(target))
                    targets.Add(target);
                List<string> targetParts;
                if (!parts.TryGetValue(target, out targetParts))
                    parts[target] = targetParts = new List<string>();
                string part = item.GetMetadata("JSONFile");
                if (!string.IsNullOrEmpty(part) && !targetParts.Contains(part))
                    targetParts.Add(part);
            }

            bool succeeded = true;
            foreach (string target in targets)
                succeeded &= Merge(target, parts[target]);

            return succeeded;
        }

        bool Merge(string target, List<string> parts)
        {
            bool wroteJSON = false;
            StringBuilder modules = new StringBuilder();
            foreach (string part in parts)
            {
                if (!File.Exists(part))
                    continue; // the compilation unit has not been rebuilt
                wroteJSON = true;

                string text;
                try
                {
                    text = File.ReadAllText(part).Trim();
                }
                catch (Exception e)
                {
                    Log.LogError("Unable to read browse information file \"{0}\": {1}", part, e.Message);
                    return false;
                }

                int end = text.LastIndexOf(']');
                if (text.Length < 2 || text[0] != '[' || end < 1)
                {
                    // not the default "-X" array format, e.g. "-Xi" requested by other options
                    Log.LogMessage(DebugTracking ? MessageImportance.High : MessageImportance.Low,
                        "{0}: unexpected JSON layout, not merged", part);
                    continue;
                }

                string body = text.Substring(1, end - 1).Trim();
                if (body.Length == 0)
                    continue;

                if (modules.Length > 0)
                    modules.Append(',');
                modules.Append(body);
            }

            if (DebugTracking)
                Log.LogMessage(MessageImportance.High, "Merging {0} into {1}",
                    string.Join(", ", parts), target);

            if (!wroteJSON)
                return true; // no compilation unit wrote browse information

            string json = modules.Length == 0 ? "[]\n" : "[\n" + modules.ToString() + "\n]\n";
            if (File.Exists(target) && File.ReadAllText(target) == json)
                return true; // keep the timestamp when nothing changed

            try
            {
                File.WriteAllText(target, json);
            }
            catch (Exception e)
            {
                Log.LogError("Unable to write browse information file \"{0}\": {1}", target, e.Message);
                return false;
            }
            return true;
        }
    }
}
