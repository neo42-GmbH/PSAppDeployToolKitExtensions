using System;
using System.IO;
using System.Linq;
using System.Security.AccessControl;

namespace PSADTNXT.IO
{
	public static class NxtPath
	{
		private static readonly char[] _invalidFileNameChars = [.. Path.GetInvalidFileNameChars(), Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar];

		/// <summary>
		/// The invalid Windows path characters. Path.GetInvalidPathChars() no longer contains '"', '&lt;', '&gt;' and '|' on .NET (Core).
		/// </summary>
		private static readonly char[] _invalidPathChars = ['"', '<', '>', '|', .. Enumerable.Range(0, 32).Select(i => (char)i)];

		/// <summary>
		/// Gets the executable name from a given file name by removing its extension.
		/// </summary>
		/// <param name="fileName">The path or name of the file.</param>
		/// <returns>The executable name without its extension.</returns>
		public static string GetExecutableName(string fileName)
		{
			if (string.IsNullOrWhiteSpace(fileName))
			{
				throw new ArgumentException("File name cannot be null or whitespace.", nameof(fileName));
			}

			var fileNameWithoutPath = Path.GetFileName(fileName);
			if (fileNameWithoutPath.EndsWith(".exe", StringComparison.OrdinalIgnoreCase))
			{
				return fileNameWithoutPath.Substring(0, fileNameWithoutPath.Length - 4);
			}
			else
			{
				return fileNameWithoutPath;
			}
		}

		/// <summary>
		/// Gets the name to use for a <see cref="PSADT.ProcessManagement.ProcessDefinition"/>.
		/// Rooted paths are returned unchanged, as PSADT matches them against the full image path (including the extension).
		/// Any other value is reduced to its executable name via <see cref="GetExecutableName(string)"/>, as PSADT matches it against the process name.
		/// </summary>
		/// <param name="fileName">The full path or name of the process.</param>
		/// <returns>The full path if rooted; otherwise the executable name without its extension.</returns>
		public static string GetProcessDefinitionName(string fileName)
		{
			if (string.IsNullOrWhiteSpace(fileName))
			{
				throw new ArgumentException("File name cannot be null or whitespace.", nameof(fileName));
			}

			return Path.IsPathRooted(fileName) ? fileName : GetExecutableName(fileName);
		}

		/// <summary>
		/// Determines whether the given path is a valid file name (i.e., it does not contain any invalid file name characters or directory separators).
		/// </summary>
		/// <param name="path">The path to validate.</param>
		/// <returns>True if the path is a valid file name; otherwise, false.</returns>
		public static bool IsFileName(string path)
		{
			return !(path.IndexOfAny(_invalidFileNameChars) >= 0);
		}

		/// <summary>
		/// Determines whether the given path is a valid file name (i.e., it does not contain any invalid file name characters or directory separators).
		/// </summary>
		/// <param name="path">The path to validate.</param>
		/// <param name="allowWildcards">Whether the wildcard characters '*' and '?' are allowed.</param>
		/// <returns>True if the path is a valid file name; otherwise, false.</returns>
		public static bool IsFileName(string path, bool allowWildcards)
		{
			return IsFileName(allowWildcards ? path.Replace('*', '_').Replace('?', '_') : path);
		}

		/// <summary>
		/// Determines whether the given value is a process name (e.g. "foo" or "foo.exe") or a rooted path to a process image (e.g. "C:\Apps\foo.exe").
		/// Relative paths and paths with environment variables are not allowed, as they cannot be matched (PSADT does not expand them either).
		/// </summary>
		/// <param name="name">The value to validate.</param>
		/// <param name="allowWildcards">Whether the wildcard characters '*' and '?' are allowed, in the name as well as in any part of a rooted path.</param>
		/// <returns>True if the value is a process name or a rooted path; otherwise, false.</returns>
		public static bool IsProcessNameOrRootedPath(string name, bool allowWildcards)
		{
			if (string.IsNullOrWhiteSpace(name))
			{
				return false;
			}

			if (!Path.IsPathRooted(name))
			{
				return IsFileName(name, allowWildcards);
			}

			if (ContainsInvalidPathChars(name) || (!allowWildcards && name.IndexOfAny(['*', '?']) >= 0))
			{
				return false;
			}

			var fileName = Path.GetFileName(name);
			return !string.IsNullOrWhiteSpace(fileName) && IsFileName(fileName, allowWildcards);
		}

		/// <summary>
		/// Determines whether the given path is a valid file path (i.e., it does not contain any invalid path characters).
		/// </summary>
		/// <param name="path">The path to validate.</param>
		/// <returns>True if the path is a valid file path; otherwise, false.</returns>
		public static bool IsValidFilePath(string path)
		{
			if (string.IsNullOrWhiteSpace(path))
			{
				return false;
			}
			return !ContainsInvalidPathChars(path);
		}

		/// <summary>
		/// Determines whether the given path contains characters that are invalid in Windows paths, independent of the runtime.
		/// </summary>
		internal static bool ContainsInvalidPathChars(string path)
		{
			return path.IndexOfAny(_invalidPathChars) >= 0;
		}

		/// <summary>
		/// A helper method that can invoke either .NET Framework or .NET Core's CreateDirectory method with the appropriate parameters, depending on the runtime environment.
		/// </summary>
		/// <param name="path"></param>
		/// <param name="access"></param>
		public static DirectoryInfo CreateDirectory(string path, DirectorySecurity access)
		{
			if (access is null)
			{
				throw new ArgumentNullException(nameof(access));
			}

#if NET8_0_OR_GREATER
			return FileSystemAclExtensions.CreateDirectory(access, path);
#else
			// .NET Framework returns a DirectoryInfo whose ToString() only yields the folder name, so recreate it from the full path.
			return new DirectoryInfo(Directory.CreateDirectory(path, access).FullName);
#endif
		}

		/// <summary>
		/// Obtain the security zone of a file
		/// </summary>
		/// <param name="filePath"> The path to the file</param>
		/// <returns>The security zone of a file if present, otherwise null</returns>
		/// <note>This function does not handle existence or permission tests</note>
		internal static SecurityZone? GetFileSecurityZone(string filePath)
		{
			try
			{
				foreach (var line in File.ReadAllLines(filePath + ":Zone.Identifier"))
				{
					if (line.StartsWith("ZoneId=") && Enum.TryParse<SecurityZone>(line.Substring(7), out var securityZone))
					{
						return securityZone;
					}
				}
			}
			catch
			{
			}
			return null;
		}
	}
}
