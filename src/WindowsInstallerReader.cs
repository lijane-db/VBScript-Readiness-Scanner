using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

namespace Lijane.VBScriptReadiness
{
    public sealed class CustomAction
    {
        public string Name { get; private set; }
        public int Type { get; private set; }
        public CustomAction(string name, int type) { Name = name; Type = type; }
    }

    public static class WindowsInstallerReader
    {
        [DllImport("msi.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
        private static extern uint MsiOpenDatabaseW(string path, IntPtr mode, out uint database);
        [DllImport("msi.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
        private static extern int MsiDatabaseIsTablePersistentW(uint database, string table);
        [DllImport("msi.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
        private static extern uint MsiDatabaseOpenViewW(uint database, string query, out uint view);
        [DllImport("msi.dll", ExactSpelling = true)]
        private static extern uint MsiViewExecute(uint view, uint arguments);
        [DllImport("msi.dll", ExactSpelling = true)]
        private static extern uint MsiViewFetch(uint view, out uint record);
        [DllImport("msi.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
        private static extern uint MsiRecordGetStringW(uint record, uint field, StringBuilder value, ref uint length);
        [DllImport("msi.dll", ExactSpelling = true)]
        private static extern int MsiRecordGetInteger(uint record, uint field);
        [DllImport("msi.dll", ExactSpelling = true)]
        private static extern uint MsiCloseHandle(uint handle);

        private static void Check(uint code, string operation)
        {
            if (code != 0) throw new InvalidOperationException(operation + " failed (Windows Installer error " + code + ").");
        }

        public static CustomAction[] Read(string path)
        {
            uint database = 0, view = 0;
            var actions = new List<CustomAction>();
            try
            {
                Check(MsiOpenDatabaseW(path, IntPtr.Zero, out database), "Open database read-only");
                int status = MsiDatabaseIsTablePersistentW(database, "CustomAction");
                if (status == 2) return actions.ToArray(); // MSICONDITION_NONE
                if (status != 1) throw new InvalidOperationException("Could not verify the CustomAction table.");
                Check(MsiDatabaseOpenViewW(database, "SELECT `Action`, `Type` FROM `CustomAction`", out view), "Open CustomAction view");
                Check(MsiViewExecute(view, 0), "Read CustomAction table");
                while (true)
                {
                    uint record = 0;
                    try
                    {
                        uint result = MsiViewFetch(view, out record);
                        if (result == 259) break; // ERROR_NO_MORE_ITEMS
                        Check(result, "Fetch CustomAction row");
                        var name = new StringBuilder(128);
                        uint length = (uint)name.Capacity;
                        uint read = MsiRecordGetStringW(record, 1, name, ref length);
                        if (read == 234) // ERROR_MORE_DATA
                        {
                            length++;
                            name = new StringBuilder((int)length);
                            read = MsiRecordGetStringW(record, 1, name, ref length);
                        }
                        Check(read, "Read action name");
                        int type = MsiRecordGetInteger(record, 2);
                        if (type == Int32.MinValue || type < 0)
                            throw new InvalidOperationException("An action has an invalid MSI type.");
                        // Keep the subtype and source bits, leaving out execution options.
                        int baseType = type & 0x3F;
                        if (baseType == 6 || baseType == 22 || baseType == 38 || baseType == 54)
                            actions.Add(new CustomAction(name.ToString(), type));
                    }
                    finally { if (record != 0) MsiCloseHandle(record); }
                }
                return actions.ToArray();
            }
            finally
            {
                if (view != 0) MsiCloseHandle(view);
                if (database != 0) MsiCloseHandle(database);
            }
        }
    }
}
