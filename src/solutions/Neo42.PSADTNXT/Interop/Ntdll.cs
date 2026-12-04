using System;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

namespace PSADTNXT.Interop
{
	internal static class Ntdll
	{
		public const int STATUS_SUCCESS = 0;
		public const int STATUS_BUFFER_OVERFLOW = unchecked((int)0x80000005);
		public const int STATUS_BUFFER_TOO_SMALL = unchecked((int)0xC0000023);

		[DllImport("ntdll.dll"), DefaultDllImportSearchPaths(DllImportSearchPath.System32)]
		public static extern int NtQueryKey(
			SafeRegistryHandle keyHandle,
			KEY_INFORMATION_CLASS keyInformationClass,
			IntPtr keyInformation,
			int length,
			out int resultLength);
	}
}
