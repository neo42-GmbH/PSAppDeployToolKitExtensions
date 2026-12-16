using System;
using System.Collections.Generic;

namespace PSADTNXT.WinGet.Configuration
{
	/// <summary>
	/// Builds the install arguments from the switches of the WinGet manifest in the same order as WinGet (ShellExecuteInstallerHandler.cpp, GetInstallerArgsTemplate).
	/// </summary>
	public sealed class NxtInstallArguments
	{
		private readonly InstallerSwitchesModel _switches;

		private readonly InstallerSwitchesModel _defaults;

		private readonly string? _silentSwitches;

		/// <summary>Whether the install location can be passed to the installer.</summary>
		public bool HasInstallLocationSwitch => !string.IsNullOrWhiteSpace(InstallLocationSwitch);

		/// <summary>Whether silent switches are defined, even if they are blank. Without them, the installer may wait for user input.</summary>
		public bool HasSilentSwitches => IsDefined(_silentSwitches);

		/// <summary>Whether the arguments of an upgrade differ from the ones of an installation.</summary>
		public bool HasUpgradeSwitches => !string.IsNullOrWhiteSpace(_switches.Upgrade);

		/// <summary>The log file to use.</summary>
		public string? LogPath { get; set; }

		/// <summary>The install location to pass to the installer. Only set it if the installer requires an install location.</summary>
		public string? InstallLocation { get; set; }

		private string? InstallLocationSwitch => IsDefined(_switches.InstallLocation) ? _switches.InstallLocation : _defaults.InstallLocation;

		/// <param name="switches">The switches of the manifest.</param>
		/// <param name="defaults">The default switches of the install method. Each of them is used if the manifest does not define the same switch.</param>
		/// <param name="silent">Whether the installation must not show any user interface. Otherwise, the progress may be shown.</param>
		public NxtInstallArguments(InstallerSwitchesModel switches, InstallerSwitchesModel defaults, bool silent)
		{
			_switches = switches ?? throw new ArgumentNullException(nameof(switches));
			_defaults = defaults ?? throw new ArgumentNullException(nameof(defaults));

			var preferred = silent ? switches.Silent : switches.SilentWithProgress;
			var preferredDefault = silent ? defaults.Silent : defaults.SilentWithProgress;
			var alternative = silent ? switches.SilentWithProgress : switches.Silent;

			// The alternative is only used if there is no default, e.g. for EXE installers
			_silentSwitches = IsDefined(preferred) ? preferred
				: IsDefined(preferredDefault) ? preferredDefault
				: alternative;
		}

		/// <summary>
		/// Gets the arguments to pass to the installer.
		/// </summary>
		/// <param name="upgrade">Whether an installed application is upgraded.</param>
		public string GetArguments(bool upgrade)
		{
			var arguments = new List<string>();
			Add(arguments, _silentSwitches);
			Add(arguments, IsDefined(_switches.Log) ? _switches.Log : _defaults.Log);
			Add(arguments, _switches.Custom);
			if (upgrade)
			{
				Add(arguments, _switches.Upgrade);
			}
			// Has to be the last argument for Nullsoft installers
			if (!string.IsNullOrWhiteSpace(InstallLocation))
			{
				Add(arguments, InstallLocationSwitch);
			}

			return ReplaceToken(ReplaceToken(string.Join(" ", arguments), "<LOGPATH>", LogPath), "<INSTALLPATH>", InstallLocation?.TrimEnd('\\'));
		}

		// A blank value is a defined one, see InstallerSwitchesModel
		private static bool IsDefined(string? value)
		{
			return !string.IsNullOrEmpty(value);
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
	}
}
