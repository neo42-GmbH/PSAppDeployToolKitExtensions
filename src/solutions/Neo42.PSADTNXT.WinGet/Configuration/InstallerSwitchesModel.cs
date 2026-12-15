namespace PSADTNXT.WinGet.Configuration
{
	/// <summary>
	/// The switches of the installer. Origin: installer manifest, <c>InstallerSwitches</c>. All switches are optional.
	/// </summary>
	/// <remarks>
	/// Other switches of the manifest may be present in the file and are ignored.
	/// An empty value is treated like a missing one. A blank value (e.g. <c>' '</c>) is used in manifests to replace a default switch with nothing.
	/// </remarks>
	public sealed record InstallerSwitchesModel
	{
		/// <summary>Installs without any user interface. Origin: <c>InstallerSwitches.Silent</c>.</summary>
		public string? Silent { get; set; }

		/// <summary>Installs without interaction, but shows the progress. Origin: <c>InstallerSwitches.SilentWithProgress</c>.</summary>
		public string? SilentWithProgress { get; set; }

		/// <summary>
		/// Sets the install location, which replaces the token <c>&lt;INSTALLPATH&gt;</c>. Only used if the installer requires an install location.
		/// Origin: <c>InstallerSwitches.InstallLocation</c>.
		/// </summary>
		public string? InstallLocation { get; set; }

		/// <summary>Sets the log file, which replaces the token <c>&lt;LOGPATH&gt;</c>. Origin: <c>InstallerSwitches.Log</c>.</summary>
		public string? Log { get; set; }

		/// <summary>Is added if an installed application is upgraded. Origin: <c>InstallerSwitches.Upgrade</c>.</summary>
		public string? Upgrade { get; set; }

		/// <summary>Is always added. Origin: <c>InstallerSwitches.Custom</c>.</summary>
		public string? Custom { get; set; }
	}
}
