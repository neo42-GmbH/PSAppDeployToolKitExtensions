using System;
using System.Runtime.InteropServices;

namespace PSADTNXT.Interop
{
	internal static class User32
	{
		[DllImport("user32.dll"), DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
		public static extern IntPtr GetShellWindow();

		[DllImport("user32.dll", SetLastError = true), DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
		public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);
	}
}
