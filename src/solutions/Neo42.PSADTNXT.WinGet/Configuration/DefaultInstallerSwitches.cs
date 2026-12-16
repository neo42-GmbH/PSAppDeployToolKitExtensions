using PSADTNXT.Deployment;

namespace PSADTNXT.WinGet.Configuration
{
	/// <summary>
	/// The default switches per install method. Like in WinGet (ManifestCommon.cpp, GetDefaultKnownSwitches), each of them is used if the manifest does not define the same switch.
	/// </summary>
	public static class DefaultInstallerSwitches
	{
		/// <summary>
		/// Gets the default switches of an install method.
		/// </summary>
		/// <param name="method">The install method.</param>
		/// <returns>The default switches. Without any switch, if WinGet does not know the install method, e.g. for EXE installers.</returns>
		/// <remarks>
		/// Unlike in WinGet, there is no default log switch for MSI, as PSADT always adds its own one.
		/// </remarks>
		public static InstallerSwitchesModel Create(DeploymentMethod method)
		{
			return method switch
			{
				DeploymentMethod.MSI => new InstallerSwitchesModel
				{
					Silent = "/quiet /norestart",
					SilentWithProgress = "/passive /norestart",
					InstallLocation = "TARGETDIR=\"<INSTALLPATH>\""
				},
				DeploymentMethod.Burn => new InstallerSwitchesModel
				{
					Silent = "/quiet /norestart",
					SilentWithProgress = "/passive /norestart",
					Log = "/log \"<LOGPATH>\"",
					InstallLocation = "TARGETDIR=\"<INSTALLPATH>\""
				},
				DeploymentMethod.InnoSetup => new InstallerSwitchesModel
				{
					Silent = "/SP- /VERYSILENT /SUPPRESSMSGBOXES /NORESTART",
					SilentWithProgress = "/SP- /SILENT /SUPPRESSMSGBOXES /NORESTART",
					Log = "/LOG=\"<LOGPATH>\"",
					InstallLocation = "/DIR=\"<INSTALLPATH>\""
				},
				DeploymentMethod.Nullsoft => new InstallerSwitchesModel
				{
					Silent = "/S",
					SilentWithProgress = "/S",
					InstallLocation = "/D=<INSTALLPATH>"
				},
				_ => new InstallerSwitchesModel()
			};
		}
	}
}
