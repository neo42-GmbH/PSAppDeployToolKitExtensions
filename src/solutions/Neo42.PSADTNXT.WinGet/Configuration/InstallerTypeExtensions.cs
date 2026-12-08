using PSADTNXT.Deployment;

namespace PSADTNXT.WinGet.Configuration
{
	public static class InstallerTypeExtensions
	{
		/// <summary>
		/// Maps a WinGet installer type to the matching deployment method.
		/// </summary>
		/// <param name="installerType">The WinGet installer type.</param>
		/// <returns>The deployment method used to install the given installer type.</returns>
		public static DeploymentMethod ToDeploymentMethod(this InstallerType installerType)
		{
			return installerType switch
			{
				InstallerType.Msi or InstallerType.Wix => DeploymentMethod.MSI,
				InstallerType.Appx or InstallerType.Msix => DeploymentMethod.AppX,
				InstallerType.Burn => DeploymentMethod.Burn,
				InstallerType.Inno => DeploymentMethod.InnoSetup,
				InstallerType.Nullsoft => DeploymentMethod.Nullsoft,
				InstallerType.Portable => DeploymentMethod.Copy,
				_ => DeploymentMethod.Setup
			};
		}
	}
}
