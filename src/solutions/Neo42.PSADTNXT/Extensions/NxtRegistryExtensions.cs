using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Linq;
using System.Runtime.InteropServices;
using Microsoft.Win32;
using PSADTNXT.Interop;

namespace PSADTNXT.Extensions
{
	public static class NxtRegistryExtensions
	{
		/// <summary>
		/// All registry views available to operating system.
		/// </summary>
		public static RegistryView[] GetAllViews()
		{
			return Environment.Is64BitOperatingSystem
				? [RegistryView.Registry32, RegistryView.Registry64]
				: [RegistryView.Registry32];
		}

		/// <summary>
		/// Deletes a registry key and all of its subkeys.
		/// </summary>
		/// <param name="key">The registry key to delete.</param>
		public static void DeleteTree(this RegistryKey key, bool throwOnMissingSubKey = false)
		{
			if (key == null)
			{
				throw new ArgumentNullException(nameof(key));
			}

			var baseKey = key.GetBaseKey();
			try
			{
				baseKey.DeleteSubKeyTree(key.Name.Substring(key.Name.IndexOf('\\') + 1), throwOnMissingSubKey);
			}
			finally
			{
				baseKey.Dispose();
			}
		}

		/// <summary>
		/// Deletes a registry key.
		/// </summary>
		/// <param name="key">The registry key to delete.</param>
		public static void Delete(this RegistryKey key, bool throwOnMissingSubKey = false)
		{
			if (key == null)
			{
				throw new ArgumentNullException(nameof(key));
			}

			var baseKey = key.GetBaseKey();
			try
			{
				baseKey.DeleteSubKey(key.Name.Substring(key.Name.IndexOf('\\') + 1), throwOnMissingSubKey);
			}
			finally
			{
				baseKey.Dispose();
			}
		}

		/// <summary>
		/// Gets the parent registry key of the specified key.
		/// </summary>
		/// <param name="key">The registry key whose parent is to be retrieved.</param>
		/// <param name="subKeyName">The name of the subkey within the parent key.</param>
		/// <param name="rights">The access rights to the parent key.</param>
		/// <returns>The parent registry key.</returns>
		public static RegistryKey GetParent(this RegistryKey key, bool writeable = false)
		{
			if (key == null)
			{
				throw new ArgumentNullException(nameof(key));
			}

			var keyPath = key.Name.Substring(
				key.Name.IndexOf('\\') + 1,
				key.Name.LastIndexOf('\\') - key.Name.IndexOf('\\')
			);

			using var baseKey = key.GetBaseKey();

			return baseKey
				.OpenSubKey(keyPath, writeable)
				?? throw new InvalidOperationException($"The parent key of '{key.Name}' is inaccessible.");
		}

		/// <summary>
		/// Gets the base registry key for the specified key.
		/// </summary>
		/// <param name="key">The registry key whose base key is to be retrieved.</param>
		/// <returns>The base registry key.</returns>
		public static RegistryKey GetBaseKey(this RegistryKey key)
		{
			if (key == null)
			{
				throw new ArgumentNullException(nameof(key));
			}

			return RegistryKey.OpenBaseKey(
				key.GetHive(),
				key.View
			);
		}

		/// <summary>
		/// Gets all values of the specified registry key.
		/// </summary>
		/// <param name="key">The registry key whose values are to be retrieved.</param>
		/// <returns>A read-only, case-insensitive dictionary of value names and data, matching how the registry treats value names.</returns>
		public static ReadOnlyDictionary<string, object?> GetValues(this RegistryKey key)
		{
			if (key == null)
			{
				throw new ArgumentNullException(nameof(key));
			}

			var values = new Dictionary<string, object?>(StringComparer.OrdinalIgnoreCase);
			foreach (var valueName in key.GetValueNames())
			{
				values[valueName] = key.GetValue(valueName);
			}

			return new ReadOnlyDictionary<string, object?>(values);
		}

		/// <summary>
		/// Gets the hive of the specified registry key.
		/// </summary>
		/// <param name="key">The registry key whose hive is to be retrieved.</param>
		/// <returns>The hive of the registry key.</returns>
		public static RegistryHive GetHive(this RegistryKey key)
		{
			if (key == null)
			{
				throw new ArgumentNullException(nameof(key));
			}

			return GetHive(key.Name);
		}

		/// <summary>
		/// Gets the hive of the specified registry key by its name.
		/// </summary>
		/// <param name="keyName">The name of the registry key whose hive is to be retrieved.</param>
		/// <returns>The hive of the registry key.</returns>
		public static RegistryHive GetHive(string keyName)
		{
			if (string.IsNullOrWhiteSpace(keyName))
			{
				throw new ArgumentNullException(nameof(keyName));
			}

			var hiveName = keyName.Split(['\\'], 2).First().TrimEnd(':').ToUpper();

			return hiveName switch
			{
				"HKEY_LOCAL_MACHINE" or "HKLM" => RegistryHive.LocalMachine,
				"HKEY_CURRENT_USER" or "HKCU" => RegistryHive.CurrentUser,
				"HKEY_CLASSES_ROOT" or "HKCR" => RegistryHive.ClassesRoot,
				"HKEY_CURRENT_CONFIG" or "HKCC" => RegistryHive.CurrentConfig,
				"HKEY_PERFORMANCE_DATA" or "HKPD" => RegistryHive.PerformanceData,
				"HKEY_USERS" or "HKU" => RegistryHive.Users,
				_ => throw new ArgumentException("The registry key does not have a valid hive.", nameof(keyName)),
			};
		}

		/// <summary>
		/// Gets the name of the registry key the handle actually points to, as resolved by the kernel.
		/// </summary>
		/// <param name="key">The registry key whose resolved name is to be retrieved.</param>
		/// <param name="name">The resolved name, starting with HKEY_LOCAL_MACHINE, HKEY_CURRENT_USER or HKEY_USERS.</param>
		/// <returns>True if the name could be resolved; otherwise, false.</returns>
		/// <remarks>
		/// Unlike <see cref="RegistryKey.Name"/>, the resolved name reflects WOW64 redirection (e.g. WOW6432Node),
		/// shared keys, and the backing key of merged views like HKEY_CLASSES_ROOT.
		/// Keys opened via HKEY_CURRENT_USER keep the HKEY_CURRENT_USER root; their class keys (HKEY_USERS\&lt;SID&gt;_Classes)
		/// are returned as HKEY_CURRENT_USER\Software\Classes. Keys of other hives that resolve into the current user's hive keep the HKEY_USERS root.
		/// Fails for keys without a kernel object behind them, like remote keys or HKEY_PERFORMANCE_DATA.
		/// </remarks>
		internal static bool TryGetResolvedName(this RegistryKey key, out string name)
		{
			name = string.Empty;
			if (!key.TryGetKernelName(out var kernelName))
			{
				return false;
			}

			// Resolve the root of HKEY_CURRENT_USER instead of guessing the SID, as it is what the handle was opened from.
			string? currentUserRoot = null;
			if (key.Name.StartsWith("HKEY_CURRENT_USER", StringComparison.OrdinalIgnoreCase))
			{
				using var currentUserKey = RegistryKey.OpenBaseKey(RegistryHive.CurrentUser, key.View);
				if (currentUserKey.TryGetKernelName(out var currentUserKernelName))
				{
					currentUserRoot = currentUserKernelName;
				}
			}

			return (currentUserRoot != null && TryReplaceRoot(kernelName, currentUserRoot + "_Classes", @"HKEY_CURRENT_USER\Software\Classes", out name)) ||
				(currentUserRoot != null && TryReplaceRoot(kernelName, currentUserRoot, "HKEY_CURRENT_USER", out name)) ||
				TryReplaceRoot(kernelName, @"\REGISTRY\MACHINE", "HKEY_LOCAL_MACHINE", out name) ||
				TryReplaceRoot(kernelName, @"\REGISTRY\USER", "HKEY_USERS", out name);
		}

		/// <summary>
		/// Gets the name of the registry key the handle actually points to, as reported by the kernel (e.g. \REGISTRY\MACHINE\SOFTWARE).
		/// </summary>
		private static bool TryGetKernelName(this RegistryKey key, out string name)
		{
			name = string.Empty;
			try
			{
				var length = 512;
				while (true)
				{
					var buffer = Marshal.AllocHGlobal(length);
					try
					{
						var status = Ntdll.NtQueryKey(key.Handle, KEY_INFORMATION_CLASS.KeyNameInformation, buffer, length, out var resultLength);
						if ((status == Ntdll.STATUS_BUFFER_OVERFLOW || status == Ntdll.STATUS_BUFFER_TOO_SMALL) && resultLength > length)
						{
							length = resultLength;
							continue;
						}
						if (status != Ntdll.STATUS_SUCCESS)
						{
							return false;
						}

						// KEY_NAME_INFORMATION: ULONG NameLength (in bytes), followed by the name (not null terminated).
						name = Marshal.PtrToStringUni(IntPtr.Add(buffer, sizeof(int)), Marshal.ReadInt32(buffer) / sizeof(char));
						return true;
					}
					finally
					{
						Marshal.FreeHGlobal(buffer);
					}
				}
			}
			catch
			{
				return false;
			}
		}

		/// <summary>
		/// Replaces the root of a registry path, if the path is the root itself or a subkey of it.
		/// </summary>
		private static bool TryReplaceRoot(string path, string root, string replacement, out string result)
		{
			if (path.StartsWith(root, StringComparison.OrdinalIgnoreCase) &&
				(path.Length == root.Length || path[root.Length] == '\\'))
			{
				result = replacement + path.Remove(0, root.Length);
				return true;
			}

			result = string.Empty;
			return false;
		}

		/// <summary>
		/// Determines whether a character is a valid character for a registry path.
		/// </summary>
		/// <param name="c"> The character to check.</param>
		/// <returns>True if the character is a valid character for a registry path; otherwise, false.</returns>
		/// <remarks>
		/// Registry names are stored as UTF-16, so any printable character is valid, including non-ASCII characters like umlauts.
		/// Only control characters (e.g. null, tab, line breaks, DEL) are rejected.
		/// </remarks>
		public static bool IsValidPathChar(char c)
		{
			return !char.IsControl(c);
		}
	}
}
