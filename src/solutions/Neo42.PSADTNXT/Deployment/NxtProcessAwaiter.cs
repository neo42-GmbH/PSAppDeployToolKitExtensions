using System;
using System.Collections;
using System.ComponentModel;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Management.Automation;
using PSADTNXT.Extensions;
using PSADTNXT.IO;

namespace PSADTNXT.Deployment
{
	public sealed class NxtProcessAwaiter : INxtAwaiter
	{
		public string Name { get; }

		public bool Exists { get; } = true;

		public TimeSpan Timeout { get; } = TimeSpan.FromSeconds(30);

		/// <summary>
		/// Matches the process name. For a rooted <see cref="Name"/> it serves as a cheap pre-filter before the image path is queried.
		/// </summary>
		private readonly WildcardPattern _namePattern;

		/// <summary>
		/// Matches the full image path. Only set if <see cref="Name"/> is a rooted path.
		/// </summary>
		private readonly WildcardPattern? _pathPattern;

		public NxtProcessAwaiter(string name, bool exists = true, TimeSpan? timeout = null)
		{
			if (string.IsNullOrWhiteSpace(name))
			{
				throw new ArgumentException("Process name cannot be null or whitespace.", nameof(name));
			}

			// Relative paths would silently be reduced to their file name, so only process names and rooted paths are allowed.
			if (!NxtPath.IsProcessNameOrRootedPath(name, allowWildcards: true))
			{
				throw new ArgumentException($"[{name}] must be a process name or a rooted path.", nameof(name));
			}

			Name = name;
			Exists = exists;
			Timeout = timeout ?? TimeSpan.FromSeconds(30);
			_namePattern = new WildcardPattern(NxtPath.GetExecutableName(Name), WildcardOptions.IgnoreCase);
			_pathPattern = Path.IsPathRooted(Name) ? new WildcardPattern(Name, WildcardOptions.IgnoreCase) : null;
		}

		public static implicit operator NxtProcessAwaiter(Hashtable hashtable)
		{
			return FromHashtable(hashtable);
		}

		public static NxtProcessAwaiter FromHashtable(Hashtable hashtable)
		{
			if (hashtable == null)
			{
				throw new ArgumentNullException(nameof(hashtable));
			}

			if (!hashtable.MatchesProperties<NxtProcessAwaiter>(out var invalidKeys))
			{
				throw new InvalidDataException($"Cannot create [{nameof(NxtProcessAwaiter)}] from object with invalid key(s) [{string.Join(", ", invalidKeys)}].");
			}

			var name = hashtable.ContainsKey("Name") && hashtable["Name"] is string nameValue
				? nameValue
				: throw new ArgumentException("Missing or invalid 'Name' value in the provided hashtable.");

#pragma warning disable IDE0075
			var exists = hashtable.ContainsKey("Exists")
				? hashtable["Exists"] is bool existsValue ? existsValue : throw new ArgumentException($"Invalid value for Exists: {hashtable["Exists"]}")
				: true;
#pragma warning restore IDE0075

			var timeout = hashtable.ContainsKey("Timeout")
				? (Convert.ToString(hashtable["Timeout"], CultureInfo.InvariantCulture) ?? string.Empty).TryParseTimeSpan(out var timeoutValue) ? timeoutValue : throw new ArgumentException($"Invalid value for Timeout: {hashtable["Timeout"]}")
				: TimeSpan.FromSeconds(30);

			return new NxtProcessAwaiter(name, exists, timeout);
		}

		public bool Evaluate()
		{
			var processes = Process.GetProcesses();
			try
			{
				return processes.Any(IsMatch) == Exists;
			}
			finally
			{
				Array.ForEach(processes, p => p.Dispose());
			}
		}

		private bool IsMatch(Process process)
		{
			if (!_namePattern.IsMatch(process.ProcessName))
			{
				return false;
			}

			if (_pathPattern is null)
			{
				return true;
			}

			try
			{
				return _pathPattern.IsMatch(process.GetImagePath());
			}
			catch (Win32Exception)
			{
				// The process has exited in the meantime or cannot be queried, so it cannot be the one we are looking for
				return false;
			}
		}

		public override string ToString()
		{
			return Name;
		}
	}
}
