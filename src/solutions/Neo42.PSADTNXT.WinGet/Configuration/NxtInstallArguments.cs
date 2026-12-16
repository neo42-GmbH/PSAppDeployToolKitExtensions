using System;
using System.Collections.Generic;
using System.Linq;

namespace PSADTNXT.WinGet.Configuration
{
	/// <summary>
	/// Builds the install arguments from the switches of the WinGet manifest in the same order as WinGet (ShellExecuteInstallerHandler.cpp, GetInstallerArgsTemplate).
	/// </summary>
	public sealed class NxtInstallArguments
	{
		private readonly InstallerSwitchesModel _switches;

		// The silent switches of the manifest, or null if the defaults of the install method are used
		private readonly string? _silentSwitches;

		/// <summary>Whether the manifest defines the silent switches, so the defaults of the install method must not be used.</summary>
		public bool ReplacesDefaults => _silentSwitches is not null;

		/// <summary>Whether the arguments of an upgrade differ from the ones of an installation.</summary>
		public bool HasUpgradeSwitches => !string.IsNullOrWhiteSpace(_switches.Upgrade);

		/// <summary>Whether the arguments contain the log switch of the manifest. Disable it if the toolkit already adds its own one.</summary>
		public bool UseLogSwitch { get; set; }

		/// <summary>The log file to use.</summary>
		public string? LogPath { get; set; }

		/// <summary>The install location to pass to the installer. Only set it if the installer requires an install location.</summary>
		public string? InstallLocation { get; set; }

		/// <summary>The install location switch to use if the manifest does not define one.</summary>
		public string? DefaultInstallLocationSwitch { get; set; }

		/// <summary>The additional arguments of the package configuration.</summary>
		public string? PackageArguments { get; set; }

		/// <param name="switches">The switches of the manifest.</param>
		/// <param name="silent">Whether the installation must not show any user interface. Otherwise, the progress may be shown.</param>
		public NxtInstallArguments(InstallerSwitchesModel switches, bool silent)
		{
			_switches = switches ?? throw new ArgumentNullException(nameof(switches));
			// Like WinGet, use the other one if the preferred one is missing
			string?[] candidates = silent ? [switches.Silent, switches.SilentWithProgress] : [switches.SilentWithProgress, switches.Silent];
			_silentSwitches = candidates.FirstOrDefault(value => !string.IsNullOrEmpty(value));
		}

		/// <summary>
		/// Gets the arguments to pass to the installer.
		/// </summary>
		/// <param name="upgrade">Whether an installed application is upgraded.</param>
		public string GetArguments(bool upgrade)
		{
			var arguments = new List<string>();
			Add(arguments, _silentSwitches);
			if (UseLogSwitch)
			{
				Add(arguments, _switches.Log);
			}
			// The package configuration may already contain the custom switches
			if (!ContainsArguments(PackageArguments, _switches.Custom))
			{
				Add(arguments, _switches.Custom);
			}
			if (!ContainsArguments(string.Join(" ", arguments), PackageArguments))
			{
				Add(arguments, PackageArguments);
			}
			if (upgrade)
			{
				Add(arguments, _switches.Upgrade);
			}
			// Has to be the last argument for Nullsoft installers
			if (!string.IsNullOrWhiteSpace(InstallLocation))
			{
				Add(arguments, string.IsNullOrEmpty(_switches.InstallLocation) ? DefaultInstallLocationSwitch : _switches.InstallLocation);
			}

			return ReplaceToken(ReplaceToken(string.Join(" ", arguments), "<LOGPATH>", LogPath), "<INSTALLPATH>", InstallLocation?.TrimEnd('\\'));
		}

		private static string ReplaceToken(string arguments, string token, string? value)
		{
			return string.IsNullOrWhiteSpace(value) ? arguments : arguments.Replace(token, value);
		}

		private static void Add(List<string> arguments, string? value)
		{
			if (!string.IsNullOrWhiteSpace(value))
			{
				arguments.Add(value!.Trim());
			}
		}

		private static bool ContainsArguments(string? arguments, string? value)
		{
#pragma warning disable CA2249 // Use of string.IndexOf is required for net framework
			return !string.IsNullOrWhiteSpace(arguments) && !string.IsNullOrWhiteSpace(value) &&
				$" {arguments} ".IndexOf($" {value!.Trim()} ", StringComparison.OrdinalIgnoreCase) >= 0;
#pragma warning restore CA2249
		}
	}
}
